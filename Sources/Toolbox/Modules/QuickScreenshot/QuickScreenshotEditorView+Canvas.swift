import AppKit
import SwiftUI

extension QuickScreenshotEditorView {
    // MARK: - Interactive Canvas

    var canvasArea: some View {
        GeometryReader { proxy in
            let viewportSize = proxy.size
            let activeCrop = uiState.draftCropRect ?? session.cropRect
            let isEditingCrop = (session.activeTool == .crop) || (uiState.draftCropRect != nil)
            let isAppliedCropPreview = (session.cropRect != nil) && !isEditingCrop
            let beautifyActive = session.beautify.enabled && session.beautify.backdrop != .none && !isEditingCrop
            let beautifyPadPx = beautifyActive ? session.beautify.padding : 0
            let fitTargetSize = CGSize(
                width: session.imagePixelSize.width + beautifyPadPx * 2,
                height: session.imagePixelSize.height + beautifyPadPx * 2
            )
            let fitScale = CanvasCoordinateMapper.fitScale(
                imageSize: fitTargetSize,
                viewportSize: viewportSize
            )
            let zoomScale = session.zoomMode.scaleFactor(fitScale: fitScale)
            let imageRect = CanvasCoordinateMapper.computeRenderedImageRect(
                imageSize: session.imagePixelSize,
                viewportSize: viewportSize,
                zoomScale: zoomScale,
                panOffset: session.panOffset
            )
            let mapper = CanvasCoordinateMapper(
                imageSize: session.imagePixelSize,
                renderedImageRect: imageRect
            )
            let activeViewCrop = activeCrop.map { mapper.imagePixelToViewRect($0) }
            let cardContentRect = (isAppliedCropPreview ? activeViewCrop : nil) ?? imageRect
            let beautifyCorner = beautifyActive
                ? min(session.beautify.cornerRadius * zoomScale, min(cardContentRect.width, cardContentRect.height) / 2)
                : 0
            let beautifyFrameRect = cardContentRect.insetBy(
                dx: -beautifyPadPx * zoomScale,
                dy: -beautifyPadPx * zoomScale
            )

            ZStack(alignment: .topLeading) {
                checkerboardBackdrop

                if beautifyActive {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(session.beautify.backdrop.swiftUIGradient)
                        .frame(width: beautifyFrameRect.width, height: beautifyFrameRect.height)
                        .position(x: beautifyFrameRect.midX, y: beautifyFrameRect.midY)
                        .shadow(color: .black.opacity(0.42), radius: 14, y: 6)
                        .allowsHitTesting(false)

                    if session.beautify.shadowEnabled {
                        RoundedRectangle(cornerRadius: beautifyCorner)
                            .fill(Color.black)
                            .frame(width: cardContentRect.width, height: cardContentRect.height)
                            .position(x: cardContentRect.midX, y: cardContentRect.midY)
                            .shadow(color: .black.opacity(0.48), radius: 18 * zoomScale, y: 8 * zoomScale)
                            .allowsHitTesting(false)
                    }
                }

                if let displayCG = uiState.cachedPixelatedImage ?? session.baseImage {
                    if isEditingCrop, let viewCrop = activeViewCrop {
                        Image(decorative: displayCG, scale: 1.0, orientation: .up)
                            .resizable()
                            .interpolation(.high)
                            .frame(width: imageRect.width, height: imageRect.height)
                            .blur(radius: 8)
                            .clipped()
                            .position(x: imageRect.midX, y: imageRect.midY)

                        Color.black.opacity(0.65)
                            .frame(width: imageRect.width, height: imageRect.height)
                            .position(x: imageRect.midX, y: imageRect.midY)
                            .allowsHitTesting(false)

                        Image(decorative: displayCG, scale: 1.0, orientation: .up)
                            .resizable()
                            .interpolation(.high)
                            .frame(width: imageRect.width, height: imageRect.height)
                            .position(x: imageRect.midX, y: imageRect.midY)
                            .clipShape(CropClipShape(rect: viewCrop))
                    } else if isAppliedCropPreview, let viewCrop = activeViewCrop {
                        if !beautifyActive {
                            Color(red: 0.06, green: 0.07, blue: 0.09)
                                .frame(width: viewCrop.width, height: viewCrop.height)
                                .position(x: viewCrop.midX, y: viewCrop.midY)
                                .shadow(color: .black.opacity(0.55), radius: 14, y: 6)
                                .allowsHitTesting(false)
                        }

                        Image(decorative: displayCG, scale: 1.0, orientation: .up)
                            .resizable()
                            .interpolation(.high)
                            .frame(width: imageRect.width, height: imageRect.height)
                            .position(x: imageRect.midX, y: imageRect.midY)
                            .clipShape(RoundedCropClipShape(rect: viewCrop, cornerRadius: beautifyCorner))
                    } else {
                        Image(decorative: displayCG, scale: 1.0, orientation: .up)
                            .resizable()
                            .interpolation(.high)
                            .frame(width: imageRect.width, height: imageRect.height)
                            .clipShape(RoundedRectangle(cornerRadius: beautifyCorner))
                            .position(x: imageRect.midX, y: imageRect.midY)
                            .shadow(color: beautifyActive ? .clear : .black.opacity(0.45), radius: 14, y: 6)
                    }
                }

                // Vector annotations + hover/selection handles + crop overlay
                Canvas { context, _ in
                    let drawAnnotations: (inout GraphicsContext, CGRect) -> Void = { targetCtx, clipRect in
                        for item in session.annotations where item.kind == .redact {
                            drawCanvasAnnotation(item, isDraft: false, in: &targetCtx, mapper: mapper, scale: zoomScale)
                        }
                        drawSpotlightScrimIfNeeded(in: &targetCtx, clipRect: clipRect, mapper: mapper, scale: zoomScale)
                        for item in session.annotations where item.kind != .redact {
                            drawCanvasAnnotation(item, isDraft: false, in: &targetCtx, mapper: mapper, scale: zoomScale)
                        }
                        if let draft = uiState.draftAnnotation {
                            drawCanvasAnnotation(draft, isDraft: true, in: &targetCtx, mapper: mapper, scale: zoomScale)
                        }
                    }

                    if isAppliedCropPreview, let viewCrop = activeViewCrop {
                        context.drawLayer { layerCtx in
                            layerCtx.clip(to: Path(roundedRect: viewCrop, cornerRadius: beautifyCorner))
                            drawAnnotations(&layerCtx, viewCrop)
                        }
                        context.stroke(
                            Path(roundedRect: viewCrop, cornerRadius: beautifyCorner),
                            with: .color(.white.opacity(0.18)),
                            lineWidth: 1
                        )
                    } else if beautifyActive {
                        context.drawLayer { layerCtx in
                            layerCtx.clip(to: Path(roundedRect: imageRect, cornerRadius: beautifyCorner))
                            drawAnnotations(&layerCtx, imageRect)
                        }
                        context.stroke(
                            Path(roundedRect: imageRect, cornerRadius: beautifyCorner),
                            with: .color(.white.opacity(0.18)),
                            lineWidth: 1
                        )
                    } else {
                        drawAnnotations(&context, imageRect)
                    }

                    if let hoveredID = uiState.hoveredAnnotationID,
                       hoveredID != session.selectedAnnotationID,
                       let hovered = session.annotations.first(where: { $0.id == hoveredID }) {
                        drawHoverChrome(for: hovered, in: &context, mapper: mapper)
                    }

                    if let selectedID = session.selectedAnnotationID,
                       let selected = session.annotations.first(where: { $0.id == selectedID }) {
                        drawSelectionChrome(for: selected, in: &context, mapper: mapper)
                    }

                    if isEditingCrop, let activeCrop {
                        drawCropOverlay(
                            cropPixelRect: activeCrop,
                            in: &context,
                            mapper: mapper
                        )
                    }
                }
                .allowsHitTesting(false)

                // Inline text editor overlay when creating/editing a text callout
                if let editingID = session.editingTextAnnotationID,
                   let textItem = session.annotations.first(where: { $0.id == editingID && $0.kind == .text }) {
                    inlineTextCalloutEditor(for: textItem, mapper: mapper, scale: zoomScale)
                }

                // Compact crop indicator when viewing cropped result outside Crop tool
                if !isEditingCrop, let crop = session.cropRect {
                    HStack(spacing: 8) {
                        Text("Cropped: \(Int(crop.width)) × \(Int(crop.height)) px")
                            .toolboxFont(.caption.weight(.medium))
                            .foregroundStyle(.white)
                        Button("Adjust") {
                            session.selectTool(.crop)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .pointerCursor()
                        Button("Reset") {
                            session.clearCrop()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .pointerCursor()
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(.ultraThickMaterial, in: Capsule())
                    .padding(12)
                }

                CanvasCursorOverlay(
                    cursor: uiState.currentCanvasCursor,
                    onExit: {
                        uiState.hoveredAnnotationID = nil
                        uiState.lastHoverViewPoint = nil
                    }
                )
                .allowsHitTesting(false)
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let viewPoint):
                    uiState.lastHoverViewPoint = viewPoint
                    updateHoverAndCursor(
                        at: viewPoint,
                        mapper: mapper,
                        zoomScale: zoomScale,
                        isEditingCrop: isEditingCrop
                    )
                case .ended:
                    uiState.hoveredAnnotationID = nil
                    uiState.lastHoverViewPoint = nil
                }
            }
            .onChange(of: session.activeTool) { _, _ in
                cancelInFlightDrag()
                if let hoverPt = uiState.lastHoverViewPoint {
                    let editingCropNow = (session.activeTool == .crop) || (uiState.draftCropRect != nil)
                    updateHoverAndCursor(at: hoverPt, mapper: mapper, zoomScale: zoomScale, isEditingCrop: editingCropNow)
                } else {
                    uiState.currentCanvasCursor = defaultCursor(for: session.activeTool)
                }
            }
            .onChange(of: session.selectedAnnotationID) { _, _ in
                if let hoverPt = uiState.lastHoverViewPoint {
                    updateHoverAndCursor(at: hoverPt, mapper: mapper, zoomScale: zoomScale, isEditingCrop: isEditingCrop)
                }
            }
            .onChange(of: session.cropRect) { _, _ in
                if let hoverPt = uiState.lastHoverViewPoint {
                    updateHoverAndCursor(at: hoverPt, mapper: mapper, zoomScale: zoomScale, isEditingCrop: isEditingCrop)
                }
            }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        handleCanvasDragChanged(value: value, mapper: mapper, zoomScale: zoomScale)
                    }
                    .onEnded { value in
                        handleCanvasDragEnded(
                            value: value,
                            mapper: mapper,
                            zoomScale: zoomScale,
                            isEditingCrop: isEditingCrop
                        )
                    }
            )
            .background(
                NonHitTestingAnchorReader { view in
                    onCanvasAnchor?(view)
                }
            )
        }
        .clipped()
    }

    var checkerboardBackdrop: some View {
        Color(red: 0.06, green: 0.07, blue: 0.09)
            .overlay(
                Canvas { context, size in
                    let step: CGFloat = 24
                    let dotColor = Color.white.opacity(0.05)
                    var y: CGFloat = step / 2
                    while y < size.height {
                        var x: CGFloat = step / 2
                        while x < size.width {
                            context.fill(
                                Path(ellipseIn: CGRect(x: x - 1, y: y - 1, width: 2, height: 2)),
                                with: .color(dotColor)
                            )
                            x += step
                        }
                        y += step
                    }
                }
                .allowsHitTesting(false)
            )
    }

    @ViewBuilder
    func inlineTextCalloutEditor(
        for item: AnnotationItem,
        mapper: CanvasCoordinateMapper,
        scale: CGFloat
    ) -> some View {
        let origin = mapper.imagePixelToViewPoint(item.startPoint)
        let fontSize = max(12, item.effectiveTextFontSize * scale)
        let fontDesign: Font.Design = item.textWeightStyle == .mono ? .monospaced : .default
        let fontWeight: Font.Weight = item.textWeightStyle == .regular ? .regular : .bold
        let corner: CGFloat = {
            if item.textCornerRadius == .large {
                return 999
            }
            return item.textCornerRadius.radiusValue * scale
        }()
        let textColor: Color = {
            if item.textBackgroundStyle == .filled {
                return (item.color == .white || item.color == .yellow) ? .black : .white
            }
            return item.color.swiftUIColor
        }()
        let bgColor: Color = {
            switch item.textBackgroundStyle {
            case .pill:
                return item.color == .black
                    ? Color.white.opacity(0.92)
                    : Color(red: 0.08, green: 0.09, blue: 0.11).opacity(0.92)
            case .filled:
                return item.color.swiftUIColor
            case .plain:
                return Color.black.opacity(0.35)
            }
        }()
        let isLightBg = (item.textBackgroundStyle == .filled && (item.color == .white || item.color == .yellow))
            || (item.textBackgroundStyle == .pill && item.color == .black)
        let borderColor: Color = isLightBg
            ? Color.black.opacity(0.28)
            : ((item.textBackgroundStyle == .filled && item.color == .black) ? Color.white.opacity(0.35) : item.color.swiftUIColor)

        let padX = max(item.textBackgroundStyle == .plain ? 2 : 4, item.effectiveTextFontSize * AnnotationItem.defaultTextPaddingXRatio(backgroundStyle: item.textBackgroundStyle, cornerRadius: item.textCornerRadius)) * scale
        let padY = max(1, item.effectiveTextFontSize * AnnotationItem.defaultTextPaddingYRatio(backgroundStyle: item.textBackgroundStyle)) * scale
        let liveText = session.annotations.first(where: { $0.id == item.id })?.text ?? item.text
        let sampleText = liveText.isEmpty ? "Type text…" : liveText
        let nsMeasureFont = AnnotationItem.makeTextFont(size: fontSize, weightStyle: item.textWeightStyle)
        let measuredWidth = (sampleText as NSString).size(withAttributes: [.font: nsMeasureFont]).width
        let fittedWidth = max(84, ceil(measuredWidth) + padX * 2 + 16)

        TextField("Type text…", text: Binding(
            get: {
                session.annotations.first(where: { $0.id == item.id })?.text ?? item.text
            },
            set: { newValue in
                session.updateTextAnnotation(id: item.id, text: newValue)
            }
        ))
        .textFieldStyle(.plain)
        .font(.system(size: fontSize, weight: fontWeight, design: fontDesign))
        .foregroundStyle(textColor)
        .environment(\.colorScheme, isLightBg ? .light : .dark)
        .padding(.horizontal, padX)
        .padding(.vertical, padY)
        .frame(width: fittedWidth)
        .background(bgColor, in: RoundedRectangle(cornerRadius: corner))
        .overlay(
            RoundedRectangle(cornerRadius: corner)
                .strokeBorder(borderColor, lineWidth: 1.5)
        )
        .onAppear {
            DispatchQueue.main.async {
                _ = NSApp.keyWindow?.focusFirstEditableTextField()
            }
        }
        .onSubmit {
            session.finishTextEditing()
        }
        .offset(x: origin.x, y: origin.y)
    }


    // MARK: - Canvas Drawing

    func drawSpotlightScrimIfNeeded(
        in context: inout GraphicsContext,
        clipRect: CGRect,
        mapper: CanvasCoordinateMapper,
        scale: CGFloat
    ) {
        var spotlightItems = session.annotations.filter {
            ($0.kind == .rectangle || $0.kind == .ellipse) && $0.fillStyle == .spotlight
        }
        if let draft = uiState.draftAnnotation,
           (draft.kind == .rectangle || draft.kind == .ellipse) && draft.fillStyle == .spotlight {
            spotlightItems.append(draft)
        }
        guard !spotlightItems.isEmpty else { return }

        var scrimPath = Path()
        scrimPath.addRect(clipRect)
        for item in spotlightItems {
            let viewRect = mapper.imagePixelToViewRect(item.rect)
            guard viewRect.width >= 1, viewRect.height >= 1 else { continue }
            if item.kind == .ellipse {
                scrimPath.addEllipse(in: viewRect)
            } else {
                let r = min(item.cornerRadius.radiusValue * scale, min(viewRect.width, viewRect.height) / 2)
                scrimPath.addRoundedRect(in: viewRect, cornerSize: CGSize(width: r, height: r))
            }
        }
        context.drawLayer { layerCtx in
            layerCtx.clip(to: Path(clipRect))
            layerCtx.fill(scrimPath, with: .color(.black.opacity(0.56)), style: FillStyle(eoFill: true))
        }
    }

    func viewStrokeStyle(for item: AnnotationItem, scale: CGFloat, lineCap: CGLineCap = .butt) -> StrokeStyle {
        let width = max(1.5, item.strokeWidth * scale)
        if item.dashStyle == .dashed {
            return StrokeStyle(
                lineWidth: width,
                lineCap: lineCap,
                lineJoin: .round,
                dash: [max(5, item.strokeWidth * 2.4 * scale), max(3.5, item.strokeWidth * 1.6 * scale)]
            )
        }
        return StrokeStyle(lineWidth: width, lineCap: lineCap, lineJoin: .round)
    }

    func drawCanvasShape(
        path: Path,
        item: AnnotationItem,
        in context: inout GraphicsContext,
        scale: CGFloat
    ) {
        switch item.fillStyle {
        case .outline, .spotlight:
            context.stroke(path, with: .color(item.color.swiftUIColor), style: viewStrokeStyle(for: item, scale: scale))
        case .tinted:
            context.fill(path, with: .color(item.color.swiftUIColor.opacity(0.18)))
            context.stroke(path, with: .color(item.color.swiftUIColor), style: viewStrokeStyle(for: item, scale: scale))
        case .solid:
            context.fill(path, with: .color(item.color.swiftUIColor))
        }
    }

    func drawCanvasAnnotation(
        _ item: AnnotationItem,
        isDraft: Bool,
        in context: inout GraphicsContext,
        mapper: CanvasCoordinateMapper,
        scale: CGFloat
    ) {
        switch item.kind {
        case .redact:
            let viewRect = mapper.imagePixelToViewRect(item.rect)
            switch item.redactStyle {
            case .solidBlack:
                context.fill(Path(viewRect), with: .color(item.redactSolidColor.swiftUIColor))
            case .blur, .pixelate, .smartErase:
                // Filtered/erased redactions are pre-baked into cachedPixelatedImage without any border;
                // show a live dashed preview box only while actively dragging a new redaction.
                if isDraft {
                    context.fill(Path(viewRect), with: .color(.white.opacity(0.10)))
                    context.stroke(
                        Path(viewRect),
                        with: .color(.white.opacity(0.75)),
                        style: StrokeStyle(lineWidth: 1.2, dash: [5, 4])
                    )
                }
            }

        case .rectangle:
            let viewRect = mapper.imagePixelToViewRect(item.rect)
            let radius = min(item.cornerRadius.radiusValue * scale, min(viewRect.width, viewRect.height) / 2)
            let path = Path(roundedRect: viewRect, cornerRadius: radius)
            drawCanvasShape(path: path, item: item, in: &context, scale: scale)

        case .ellipse:
            let viewRect = mapper.imagePixelToViewRect(item.rect)
            let path = Path(ellipseIn: viewRect)
            drawCanvasShape(path: path, item: item, in: &context, scale: scale)

        case .highlighter:
            let alpha = item.highlighterOpacity.alpha
            var hlContext = context
            hlContext.blendMode = .multiply
            if item.highlighterMode == .box {
                let viewRect = mapper.imagePixelToViewRect(item.rect)
                let path = Path(roundedRect: viewRect, cornerRadius: max(2, 4 * scale))
                hlContext.fill(path, with: .color(item.color.swiftUIColor.opacity(alpha)))
            } else {
                guard !item.points.isEmpty else { return }
                var path = Path()
                let first = mapper.imagePixelToViewPoint(item.points[0])
                path.move(to: first)
                for pt in item.points.dropFirst() {
                    path.addLine(to: mapper.imagePixelToViewPoint(pt))
                }
                hlContext.stroke(
                    path,
                    with: .color(item.color.swiftUIColor.opacity(alpha)),
                    style: StrokeStyle(lineWidth: max(8, item.strokeWidth * 4.2 * scale), lineCap: .round, lineJoin: .round)
                )
            }

        case .arrow:
            let start = mapper.imagePixelToViewPoint(item.startPoint)
            let end = mapper.imagePixelToViewPoint(item.endPoint)
            let dx = end.x - start.x
            let dy = end.y - start.y
            let length = hypot(dx, dy)
            guard length >= 2 else { return }
            let angle = atan2(dy, dx)
            let headLen = max(10, item.strokeWidth * 4.0 * scale)
            let headAngle: CGFloat = .pi / 6.5

            switch item.arrowStyle {
            case .line:
                var line = Path()
                line.move(to: start)
                line.addLine(to: end)
                context.stroke(line, with: .color(item.color.swiftUIColor), style: viewStrokeStyle(for: item, scale: scale, lineCap: .round))

            case .standard:
                let shaftEnd = CGPoint(
                    x: end.x - cos(angle) * headLen * 0.65,
                    y: end.y - sin(angle) * headLen * 0.65
                )
                var shaft = Path()
                shaft.move(to: start)
                shaft.addLine(to: shaftEnd)
                context.stroke(shaft, with: .color(item.color.swiftUIColor), style: viewStrokeStyle(for: item, scale: scale, lineCap: .round))
                drawCanvasArrowHead(tip: end, angle: angle, headLen: headLen, headAngle: headAngle, color: item.color.swiftUIColor, in: &context)

            case .doubleHeaded:
                let trim = min(length * 0.35, headLen * 0.65)
                let shaftStart = CGPoint(x: start.x + cos(angle) * trim, y: start.y + sin(angle) * trim)
                let shaftEnd = CGPoint(x: end.x - cos(angle) * trim, y: end.y - sin(angle) * trim)
                var shaft = Path()
                shaft.move(to: shaftStart)
                shaft.addLine(to: shaftEnd)
                context.stroke(shaft, with: .color(item.color.swiftUIColor), style: viewStrokeStyle(for: item, scale: scale, lineCap: .round))
                drawCanvasArrowHead(tip: end, angle: angle, headLen: headLen, headAngle: headAngle, color: item.color.swiftUIColor, in: &context)
                drawCanvasArrowHead(tip: start, angle: angle + .pi, headLen: headLen, headAngle: headAngle, color: item.color.swiftUIColor, in: &context)

            case .tapered:
                let perpX = -sin(angle)
                let perpY = cos(angle)
                let viewStroke = max(1.5, item.strokeWidth * scale)
                let tailHalf = max(0.9, viewStroke * 0.32)
                let neckHalf = max(2.0, viewStroke * 0.92)
                let neckDist = min(length * 0.8, headLen * 0.72)
                let neckCenter = CGPoint(x: end.x - cos(angle) * neckDist, y: end.y - sin(angle) * neckDist)
                let wingDist = min(length * 0.95, headLen * 1.08)
                let wingHalf = max(headLen * 0.52, neckHalf * 2.1)
                let wingCenter = CGPoint(x: end.x - cos(angle) * wingDist, y: end.y - sin(angle) * wingDist)

                var tapered = Path()
                tapered.move(to: CGPoint(x: start.x + perpX * tailHalf, y: start.y + perpY * tailHalf))
                tapered.addLine(to: CGPoint(x: neckCenter.x + perpX * neckHalf, y: neckCenter.y + perpY * neckHalf))
                tapered.addLine(to: CGPoint(x: wingCenter.x + perpX * wingHalf, y: wingCenter.y + perpY * wingHalf))
                tapered.addLine(to: end)
                tapered.addLine(to: CGPoint(x: wingCenter.x - perpX * wingHalf, y: wingCenter.y - perpY * wingHalf))
                tapered.addLine(to: CGPoint(x: neckCenter.x - perpX * neckHalf, y: neckCenter.y - perpY * neckHalf))
                tapered.addLine(to: CGPoint(x: start.x - perpX * tailHalf, y: start.y - perpY * tailHalf))
                tapered.closeSubpath()
                context.fill(tapered, with: .color(item.color.swiftUIColor))
            }

        case .step:
            let center = mapper.imagePixelToViewPoint(item.startPoint)
            let radius = max(10, item.effectiveStepRadius * scale)
            let circleRect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
            switch item.stepStyle {
            case .filled:
                context.fill(Path(ellipseIn: circleRect), with: .color(item.color.swiftUIColor))
                let rimColor: Color = item.color == .white ? Color.black.opacity(0.22) : Color.white.opacity(0.9)
                context.stroke(Path(ellipseIn: circleRect), with: .color(rimColor), lineWidth: max(1.5, radius * 0.11))
                let textColor: Color = (item.color == .white || item.color == .yellow) ? .black : .white
                let resolved = context.resolve(
                    Text("\(item.stepNumber)")
                        .font(.system(size: radius * 1.05, weight: .bold))
                        .foregroundStyle(textColor)
                )
                context.draw(resolved, at: center, anchor: .center)
            case .outlined:
                let bgColor: Color = (item.color == .white || item.color == .yellow)
                    ? Color(red: 0.08, green: 0.09, blue: 0.11).opacity(0.92)
                    : Color.white.opacity(0.95)
                context.fill(Path(ellipseIn: circleRect), with: .color(bgColor))
                context.stroke(Path(ellipseIn: circleRect), with: .color(item.color.swiftUIColor), lineWidth: max(2.0, radius * 0.16))
                let resolved = context.resolve(
                    Text("\(item.stepNumber)")
                        .font(.system(size: radius * 1.05, weight: .bold))
                        .foregroundStyle(item.color.swiftUIColor)
                )
                context.draw(resolved, at: center, anchor: .center)
            }

        case .text:
            guard session.editingTextAnnotationID != item.id else { return }
            let layout = item.textLayout()
            guard !layout.content.isEmpty else { return }

            let pill = mapper.imagePixelToViewRect(layout.pillRect)
            let corner = item.textCornerRadius.resolvedRadius(forHeight: layout.pillRect.height) * scale
            let textColor: Color = {
                if item.textBackgroundStyle == .filled {
                    return (item.color == .white || item.color == .yellow) ? .black : .white
                }
                return item.color.swiftUIColor
            }()

            switch item.textBackgroundStyle {
            case .pill:
                let backdrop: Color = item.color == .black ? .white.opacity(0.92) : Color(red: 0.08, green: 0.09, blue: 0.11).opacity(0.86)
                context.fill(Path(roundedRect: pill, cornerRadius: corner), with: .color(backdrop))
                context.stroke(Path(roundedRect: pill, cornerRadius: corner), with: .color(item.color.swiftUIColor.opacity(0.55)), lineWidth: 1.5)
            case .filled:
                context.fill(Path(roundedRect: pill, cornerRadius: corner), with: .color(item.color.swiftUIColor))
                if item.color == .black {
                    context.stroke(Path(roundedRect: pill, cornerRadius: corner), with: .color(Color.white.opacity(0.20)), lineWidth: 1.2)
                }
            case .plain:
                break
            }

            // Render typography at native font size inside a scaled GraphicsContext so pinch zoom
            // never triggers optical font drift or unintended multi-line wrapping.
            var textCtx = context
            textCtx.translateBy(x: pill.midX, y: pill.midY)
            textCtx.scaleBy(x: scale, y: scale)
            let swiftUIFont = Font(layout.font as CTFont)
            if item.textBackgroundStyle == .plain {
                let shadowColor: Color = item.color == .black ? .white.opacity(0.85) : .black.opacity(0.85)
                let shadowResolved = textCtx.resolve(
                    Text(layout.content)
                        .font(swiftUIFont)
                        .foregroundStyle(shadowColor)
                )
                textCtx.draw(shadowResolved, at: CGPoint(x: 1, y: 1.5), anchor: .center)
            }
            let resolved = textCtx.resolve(
                Text(layout.content)
                    .font(swiftUIFont)
                    .foregroundStyle(textColor)
            )
            textCtx.draw(resolved, at: .zero, anchor: .center)
        }
    }

    func drawCanvasArrowHead(
        tip: CGPoint,
        angle: CGFloat,
        headLen: CGFloat,
        headAngle: CGFloat,
        color: Color,
        in context: inout GraphicsContext
    ) {
        var head = Path()
        head.move(to: tip)
        head.addLine(to: CGPoint(x: tip.x - cos(angle - headAngle) * headLen, y: tip.y - sin(angle - headAngle) * headLen))
        head.addLine(to: CGPoint(x: tip.x - cos(angle + headAngle) * headLen, y: tip.y - sin(angle + headAngle) * headLen))
        head.closeSubpath()
        context.fill(head, with: .color(color))
    }

    func drawHoverChrome(
        for item: AnnotationItem,
        in context: inout GraphicsContext,
        mapper: CanvasCoordinateMapper
    ) {
        if item.kind == .arrow {
            var line = Path()
            line.move(to: mapper.imagePixelToViewPoint(item.startPoint))
            line.addLine(to: mapper.imagePixelToViewPoint(item.endPoint))
            context.stroke(
                line,
                with: .color(.blue.opacity(0.45)),
                style: StrokeStyle(lineWidth: 2, dash: [4, 3])
            )
            return
        }
        let bounds = mapper.imagePixelToViewRect(item.boundingRect)
        if item.kind == .step {
            context.stroke(
                Path(ellipseIn: bounds.insetBy(dx: -3, dy: -3)),
                with: .color(.blue.opacity(0.5)),
                style: StrokeStyle(lineWidth: 1.5)
            )
            return
        }
        context.stroke(
            Path(bounds),
            with: .color(.blue.opacity(0.45)),
            style: StrokeStyle(lineWidth: 1)
        )
    }

    func drawSelectionChrome(
        for item: AnnotationItem,
        in context: inout GraphicsContext,
        mapper: CanvasCoordinateMapper
    ) {
        if item.kind == .text && session.editingTextAnnotationID == item.id {
            return
        }
        if item.kind == .arrow {
            for pt in [item.startPoint, item.endPoint] {
                let vp = mapper.imagePixelToViewPoint(pt)
                let handle = CGRect(x: vp.x - 5.5, y: vp.y - 5.5, width: 11, height: 11)
                context.fill(Path(ellipseIn: handle), with: .color(.white))
                context.stroke(Path(ellipseIn: handle), with: .color(.blue), lineWidth: 1.8)
            }
            return
        }

        let bounds = mapper.imagePixelToViewRect(item.boundingRect)
        if item.kind == .step {
            context.stroke(
                Path(ellipseIn: bounds.insetBy(dx: -3.5, dy: -3.5)),
                with: .color(.blue.opacity(0.95)),
                style: StrokeStyle(lineWidth: 2)
            )
            return
        }

        context.stroke(
            Path(bounds),
            with: .color(.blue.opacity(0.9)),
            style: StrokeStyle(lineWidth: 1.4, dash: [5, 3])
        )

        let showCorners = item.kind == .rectangle
            || item.kind == .ellipse
            || (item.kind == .redact && !item.isAutoRedacted)
            || (item.kind == .highlighter && item.highlighterMode == .box)
            || (item.kind == .text && session.editingTextAnnotationID != item.id)
        if showCorners {
            let corners = [
                CGPoint(x: bounds.minX, y: bounds.minY),
                CGPoint(x: bounds.maxX, y: bounds.minY),
                CGPoint(x: bounds.minX, y: bounds.maxY),
                CGPoint(x: bounds.maxX, y: bounds.maxY)
            ]
            for corner in corners {
                let handle = CGRect(x: corner.x - 5, y: corner.y - 5, width: 10, height: 10)
                context.fill(Path(roundedRect: handle, cornerRadius: 2), with: .color(.white))
                context.stroke(Path(roundedRect: handle, cornerRadius: 2), with: .color(.blue), lineWidth: 1.5)
            }

            if item.kind == .text && session.editingTextAnnotationID != item.id {
                var edgeRects: [CGRect] = []
                if bounds.width >= 34 {
                    edgeRects.append(CGRect(x: bounds.midX - 7, y: bounds.minY - 2.5, width: 14, height: 5))
                    edgeRects.append(CGRect(x: bounds.midX - 7, y: bounds.maxY - 2.5, width: 14, height: 5))
                }
                if bounds.height >= 24 {
                    edgeRects.append(CGRect(x: bounds.minX - 2.5, y: bounds.midY - 7, width: 5, height: 14))
                    edgeRects.append(CGRect(x: bounds.maxX - 2.5, y: bounds.midY - 7, width: 5, height: 14))
                }
                for edgeHandle in edgeRects {
                    context.fill(Path(roundedRect: edgeHandle, cornerRadius: 2.5), with: .color(.white))
                    context.stroke(Path(roundedRect: edgeHandle, cornerRadius: 2.5), with: .color(.blue), lineWidth: 1.4)
                }
            }
        }
    }

    func drawCropOverlay(
        cropPixelRect: CGRect,
        in context: inout GraphicsContext,
        mapper: CanvasCoordinateMapper
    ) {
        let viewCrop = mapper.imagePixelToViewRect(cropPixelRect)
        context.stroke(Path(viewCrop), with: .color(.white), lineWidth: 1.5)

        // Subtle rule-of-thirds interior guides
        if viewCrop.width >= 36, viewCrop.height >= 36 {
            var guides = Path()
            for fraction in [1.0 / 3.0, 2.0 / 3.0] {
                let x = viewCrop.minX + viewCrop.width * fraction
                guides.move(to: CGPoint(x: x, y: viewCrop.minY))
                guides.addLine(to: CGPoint(x: x, y: viewCrop.maxY))
                let y = viewCrop.minY + viewCrop.height * fraction
                guides.move(to: CGPoint(x: viewCrop.minX, y: y))
                guides.addLine(to: CGPoint(x: viewCrop.maxX, y: y))
            }
            context.stroke(guides, with: .color(.white.opacity(0.28)), lineWidth: 0.75)
        }

        // 4 corner handles + 4 edge midpoint bars
        let corners = [
            CGPoint(x: viewCrop.minX, y: viewCrop.minY),
            CGPoint(x: viewCrop.maxX, y: viewCrop.minY),
            CGPoint(x: viewCrop.minX, y: viewCrop.maxY),
            CGPoint(x: viewCrop.maxX, y: viewCrop.maxY)
        ]
        for corner in corners {
            let handle = CGRect(x: corner.x - 5, y: corner.y - 5, width: 10, height: 10)
            context.fill(Path(roundedRect: handle, cornerRadius: 2), with: .color(.white))
            context.stroke(Path(roundedRect: handle, cornerRadius: 2), with: .color(.black.opacity(0.65)), lineWidth: 1)
        }

        if viewCrop.width >= 40 {
            for edgeY in [viewCrop.minY, viewCrop.maxY] {
                let bar = CGRect(x: viewCrop.midX - 10, y: edgeY - 2, width: 20, height: 4)
                context.fill(Path(roundedRect: bar, cornerRadius: 2), with: .color(.white))
                context.stroke(Path(roundedRect: bar, cornerRadius: 2), with: .color(.black.opacity(0.55)), lineWidth: 0.75)
            }
        }
        if viewCrop.height >= 40 {
            for edgeX in [viewCrop.minX, viewCrop.maxX] {
                let bar = CGRect(x: edgeX - 2, y: viewCrop.midY - 10, width: 4, height: 20)
                context.fill(Path(roundedRect: bar, cornerRadius: 2), with: .color(.white))
                context.stroke(Path(roundedRect: bar, cornerRadius: 2), with: .color(.black.opacity(0.55)), lineWidth: 0.75)
            }
        }
    }
}
