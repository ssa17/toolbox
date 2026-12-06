import AppKit
import SwiftUI

extension QuickScreenshotEditorView {
    // MARK: - Cursor & Hit Helpers

    func defaultCursor(for tool: ScreenshotTool) -> NSCursor {
        switch tool {
        case .select: return .arrow
        case .text: return .iBeam
        case .arrow, .rectangle, .ellipse, .highlighter, .step, .redact, .crop:
            return .crosshair
        }
    }

    func cursorForRectCorner(_ corner: QuickScreenshotEditorUIState.RectCorner) -> NSCursor {
        if #available(macOS 15.0, *) {
            switch corner {
            case .topLeft: return .frameResize(position: .topLeft, directions: .all)
            case .topRight: return .frameResize(position: .topRight, directions: .all)
            case .bottomLeft: return .frameResize(position: .bottomLeft, directions: .all)
            case .bottomRight: return .frameResize(position: .bottomRight, directions: .all)
            }
        }
        return .crosshair
    }

    func cursorForCropHandle(_ handle: QuickScreenshotEditorUIState.CropHandle) -> NSCursor {
        switch handle {
        case .topLeft:
            return cursorForRectCorner(.topLeft)
        case .topRight:
            return cursorForRectCorner(.topRight)
        case .bottomLeft:
            return cursorForRectCorner(.bottomLeft)
        case .bottomRight:
            return cursorForRectCorner(.bottomRight)
        case .top, .bottom:
            return .resizeUpDown
        case .left, .right:
            return .resizeLeftRight
        }
    }

    func hitTestSelectionHandle(
        at viewPoint: CGPoint,
        mapper: CanvasCoordinateMapper
    ) -> QuickScreenshotEditorUIState.SelectionHandleHit? {
        guard let selectedID = session.selectedAnnotationID,
              let selected = session.annotations.first(where: { $0.id == selectedID }) else {
            return nil
        }
        if selected.kind == .arrow {
            let startView = mapper.imagePixelToViewPoint(selected.startPoint)
            let endView = mapper.imagePixelToViewPoint(selected.endPoint)
            if hypot(viewPoint.x - startView.x, viewPoint.y - startView.y) <= 15 {
                return .arrowEndpoint(item: selected, isStart: true)
            }
            if hypot(viewPoint.x - endView.x, viewPoint.y - endView.y) <= 15 {
                return .arrowEndpoint(item: selected, isStart: false)
            }
            return nil
        }
        if selected.kind == .rectangle || selected.kind == .ellipse || (selected.kind == .redact && !selected.isAutoRedacted) || (selected.kind == .highlighter && selected.highlighterMode == .box) {
            let viewBounds = mapper.imagePixelToViewRect(selected.rect)
            let handleTargets: [(QuickScreenshotEditorUIState.RectCorner, CGPoint)] = [
                (.topLeft, CGPoint(x: viewBounds.minX, y: viewBounds.minY)),
                (.topRight, CGPoint(x: viewBounds.maxX, y: viewBounds.minY)),
                (.bottomLeft, CGPoint(x: viewBounds.minX, y: viewBounds.maxY)),
                (.bottomRight, CGPoint(x: viewBounds.maxX, y: viewBounds.maxY))
            ]
            if let hit = handleTargets.first(where: { hypot(viewPoint.x - $0.1.x, viewPoint.y - $0.1.y) <= 15 }) {
                return .rectCorner(item: selected, corner: hit.0)
            }
        }
        if selected.kind == .text && session.editingTextAnnotationID != selected.id {
            let pixelBounds = selected.boundingRect
            let viewBounds = mapper.imagePixelToViewRect(pixelBounds)
            let handleTargets: [(QuickScreenshotEditorUIState.RectCorner, CGPoint)] = [
                (.topLeft, CGPoint(x: viewBounds.minX, y: viewBounds.minY)),
                (.topRight, CGPoint(x: viewBounds.maxX, y: viewBounds.minY)),
                (.bottomLeft, CGPoint(x: viewBounds.minX, y: viewBounds.maxY)),
                (.bottomRight, CGPoint(x: viewBounds.maxX, y: viewBounds.maxY))
            ]
            if let hit = handleTargets.first(where: { hypot(viewPoint.x - $0.1.x, viewPoint.y - $0.1.y) <= 14 }) {
                return .textCorner(item: selected, bounds: pixelBounds, corner: hit.0)
            }
            var edgeTargets: [(QuickScreenshotEditorUIState.BoxEdge, CGPoint)] = []
            if viewBounds.width >= 34 {
                edgeTargets.append((.top, CGPoint(x: viewBounds.midX, y: viewBounds.minY)))
                edgeTargets.append((.bottom, CGPoint(x: viewBounds.midX, y: viewBounds.maxY)))
            }
            if viewBounds.height >= 24 {
                edgeTargets.append((.left, CGPoint(x: viewBounds.minX, y: viewBounds.midY)))
                edgeTargets.append((.right, CGPoint(x: viewBounds.maxX, y: viewBounds.midY)))
            }
            if let edgeHit = edgeTargets.first(where: { hypot(viewPoint.x - $0.1.x, viewPoint.y - $0.1.y) <= 12 }) {
                return .textEdge(item: selected, bounds: pixelBounds, edge: edgeHit.0)
            }
        }
        return nil
    }

    func hitTestCropHandle(
        at viewPoint: CGPoint,
        cropPixelRect: CGRect,
        mapper: CanvasCoordinateMapper
    ) -> QuickScreenshotEditorUIState.CropHandle? {
        let viewCrop = mapper.imagePixelToViewRect(cropPixelRect)
        let cornerTargets: [(QuickScreenshotEditorUIState.CropHandle, CGPoint)] = [
            (.topLeft, CGPoint(x: viewCrop.minX, y: viewCrop.minY)),
            (.topRight, CGPoint(x: viewCrop.maxX, y: viewCrop.minY)),
            (.bottomLeft, CGPoint(x: viewCrop.minX, y: viewCrop.maxY)),
            (.bottomRight, CGPoint(x: viewCrop.maxX, y: viewCrop.maxY))
        ]
        if let hit = cornerTargets.first(where: { hypot(viewPoint.x - $0.1.x, viewPoint.y - $0.1.y) <= 15 }) {
            return hit.0
        }
        let edgeTargets: [(QuickScreenshotEditorUIState.CropHandle, CGPoint)] = [
            (.top, CGPoint(x: viewCrop.midX, y: viewCrop.minY)),
            (.bottom, CGPoint(x: viewCrop.midX, y: viewCrop.maxY)),
            (.left, CGPoint(x: viewCrop.minX, y: viewCrop.midY)),
            (.right, CGPoint(x: viewCrop.maxX, y: viewCrop.midY))
        ]
        if let hit = edgeTargets.first(where: { hypot(viewPoint.x - $0.1.x, viewPoint.y - $0.1.y) <= 15 }) {
            return hit.0
        }
        return nil
    }

    func resolveCanvasCursor(
        at viewPoint: CGPoint,
        mapper: CanvasCoordinateMapper,
        zoomScale: CGFloat,
        isEditingCrop: Bool
    ) -> (NSCursor, UUID?) {
        if isEditingCrop {
            if let crop = uiState.draftCropRect ?? session.cropRect {
                if let handle = hitTestCropHandle(at: viewPoint, cropPixelRect: crop, mapper: mapper) {
                    return (cursorForCropHandle(handle), nil)
                }
                if mapper.imagePixelToViewRect(crop).contains(viewPoint) {
                    return (.openHand, nil)
                }
            }
            return (.crosshair, nil)
        }

        if let handleHit = hitTestSelectionHandle(at: viewPoint, mapper: mapper) {
            switch handleHit {
            case .arrowEndpoint:
                return (.pointingHand, session.selectedAnnotationID)
            case .rectCorner(_, let corner), .textCorner(_, _, let corner):
                return (cursorForRectCorner(corner), session.selectedAnnotationID)
            case .textEdge(_, _, let edge):
                let edgeCursor: NSCursor = (edge == .top || edge == .bottom) ? .resizeUpDown : .resizeLeftRight
                return (edgeCursor, session.selectedAnnotationID)
            }
        }

        let pixelTol = max(8, 13 / max(zoomScale, 0.25))
        let hoverPixel = mapper.viewPointToImagePixel(viewPoint)
        if let hit = session.hitTestAnnotation(
            at: hoverPixel,
            tolerance: pixelTol,
            directEditMode: session.activeTool != .select,
            includeRedactions: session.activeTool == .select || session.activeTool == .redact
        ) {
            return (hit.isAutoRedacted ? .pointingHand : .openHand, hit.id)
        }

        return (defaultCursor(for: session.activeTool), nil)
    }

    func updateHoverAndCursor(
        at viewPoint: CGPoint,
        mapper: CanvasCoordinateMapper,
        zoomScale: CGFloat,
        isEditingCrop: Bool
    ) {
        guard uiState.dragStartPixel == nil else { return }
        let (cursor, hoveredID) = resolveCanvasCursor(
            at: viewPoint,
            mapper: mapper,
            zoomScale: zoomScale,
            isEditingCrop: isEditingCrop
        )
        if uiState.hoveredAnnotationID != hoveredID {
            uiState.hoveredAnnotationID = hoveredID
        }
        if uiState.currentCanvasCursor !== cursor {
            uiState.currentCanvasCursor = cursor
        }
    }

    // MARK: - Pointer & Drag Gestures

    func handleCanvasDragChanged(
        value: DragGesture.Value,
        mapper: CanvasCoordinateMapper,
        zoomScale: CGFloat
    ) {
        let currentPixel = mapper.viewPointToImagePixel(value.location)

        if uiState.dragStartPixel == nil {
            let startPixel = mapper.viewPointToImagePixel(value.startLocation)
            uiState.dragStartPixel = startPixel
            uiState.dragStartViewPoint = value.startLocation
            uiState.dragInitialPan = session.panOffset
            let wasEditingText = (session.editingTextAnnotationID != nil)
            let hadSelection = (session.selectedAnnotationID != nil)
            session.finishTextEditing()

            if session.activeTool == .crop {
                if let crop = session.cropRect {
                    if let cropHandle = hitTestCropHandle(at: value.startLocation, cropPixelRect: crop, mapper: mapper) {
                        uiState.dragMode = .resizeCropHandle(initialCrop: crop, handle: cropHandle)
                        uiState.draftCropRect = crop
                        PointerCursorNSView.activeDragCursor = cursorForCropHandle(cropHandle)
                        return
                    }
                    if mapper.imagePixelToViewRect(crop).contains(value.startLocation) {
                        uiState.dragMode = .moveCrop(initialCrop: crop)
                        uiState.draftCropRect = crop
                        PointerCursorNSView.activeDragCursor = .closedHand
                        return
                    }
                }
                uiState.dragMode = .drawCrop
                uiState.draftCropRect = CGRect(origin: startPixel, size: .zero)
                PointerCursorNSView.activeDragCursor = .crosshair
                return
            }

            if let handleHit = hitTestSelectionHandle(at: value.startLocation, mapper: mapper) {
                switch handleHit {
                case .arrowEndpoint(let item, let isStart):
                    uiState.dragInitialAnnotations = session.annotations
                    uiState.dragMode = .moveArrowEndpoint(initialItem: item, isStart: isStart)
                    PointerCursorNSView.activeDragCursor = .closedHand
                case .rectCorner(let item, let corner):
                    uiState.dragInitialAnnotations = session.annotations
                    uiState.dragMode = .resizeRectHandle(initialItem: item, corner: corner)
                    PointerCursorNSView.activeDragCursor = cursorForRectCorner(corner)
                case .textCorner(let item, let bounds, let corner):
                    uiState.dragInitialAnnotations = session.annotations
                    uiState.dragMode = .resizeTextHandle(initialItem: item, initialBounds: bounds, corner: corner)
                    PointerCursorNSView.activeDragCursor = cursorForRectCorner(corner)
                case .textEdge(let item, let bounds, let edge):
                    uiState.dragInitialAnnotations = session.annotations
                    uiState.dragMode = .resizeTextEdge(initialItem: item, initialBounds: bounds, edge: edge)
                    PointerCursorNSView.activeDragCursor = (edge == .top || edge == .bottom) ? .resizeUpDown : .resizeLeftRight
                }
                return
            }

            let pixelTol = max(8, 13 / max(zoomScale, 0.25))
            if let hit = session.hitTestAnnotation(
                at: startPixel,
                tolerance: pixelTol,
                directEditMode: session.activeTool != .select,
                includeRedactions: session.activeTool == .select || session.activeTool == .redact
            ) {
                session.selectedAnnotationID = hit.id
                if hit.isAutoRedacted {
                    uiState.dragMode = .none
                    PointerCursorNSView.activeDragCursor = .pointingHand
                } else {
                    uiState.dragInitialAnnotations = session.annotations
                    uiState.dragMode = .moveSelected(initialItem: hit)
                    PointerCursorNSView.activeDragCursor = .closedHand
                }
                return
            }

            session.selectedAnnotationID = nil
            switch session.activeTool {
            case .select:
                uiState.dragMode = .panCanvas
                PointerCursorNSView.activeDragCursor = .closedHand
            case .step, .text:
                uiState.dragMode = (wasEditingText || hadSelection) ? .none : .placeTap
            default:
                if wasEditingText || hadSelection {
                    uiState.dragMode = .none
                } else {
                    uiState.dragMode = .drawNew
                    uiState.draftAnnotation = makeDraftAnnotation(start: startPixel, current: currentPixel, previous: nil)
                    PointerCursorNSView.activeDragCursor = .crosshair
                }
            }
            return
        }

        let startPixel = uiState.dragStartPixel ?? currentPixel
        let shiftPressed = NSEvent.modifierFlags.contains(.shift)
        switch uiState.dragMode {
        case .none, .placeTap:
            break
        case .drawNew:
            uiState.draftAnnotation = makeDraftAnnotation(
                start: startPixel,
                current: currentPixel,
                previous: uiState.draftAnnotation,
                shiftPressed: shiftPressed
            )
        case .drawCrop:
            let aspect = session.toolPresets.crop.aspectRatio.ratio ?? (shiftPressed ? 1.0 : nil)
            uiState.draftCropRect = constrainedRect(start: startPixel, current: currentPixel, aspectRatio: aspect, maxSize: session.imagePixelSize)
        case .moveCrop(let initialCrop):
            let maxW = max(1, session.imagePixelSize.width)
            let maxH = max(1, session.imagePixelSize.height)
            let dx = currentPixel.x - startPixel.x
            let dy = currentPixel.y - startPixel.y
            let clampedX = min(max(0, initialCrop.minX + dx), max(0, maxW - initialCrop.width))
            let clampedY = min(max(0, initialCrop.minY + dy), max(0, maxH - initialCrop.height))
            uiState.draftCropRect = CGRect(x: clampedX, y: clampedY, width: initialCrop.width, height: initialCrop.height)
        case .resizeCropHandle(let initialCrop, let handle):
            let maxW = max(12, session.imagePixelSize.width)
            let maxH = max(12, session.imagePixelSize.height)
            let clampedX = min(max(0, currentPixel.x), maxW)
            let clampedY = min(max(0, currentPixel.y), maxH)
            var left = initialCrop.minX
            var right = initialCrop.maxX
            var top = initialCrop.minY
            var bottom = initialCrop.maxY
            switch handle {
            case .topLeft:
                left = min(clampedX, right - 12)
                top = min(clampedY, bottom - 12)
            case .topRight:
                right = max(clampedX, left + 12)
                top = min(clampedY, bottom - 12)
            case .bottomLeft:
                left = min(clampedX, right - 12)
                bottom = max(clampedY, top + 12)
            case .bottomRight:
                right = max(clampedX, left + 12)
                bottom = max(clampedY, top + 12)
            case .top:
                top = min(clampedY, bottom - 12)
            case .bottom:
                bottom = max(clampedY, top + 12)
            case .left:
                left = min(clampedX, right - 12)
            case .right:
                right = max(clampedX, left + 12)
            }
            var candidate = CGRect(x: left, y: top, width: right - left, height: bottom - top)
            if let aspect = session.toolPresets.crop.aspectRatio.ratio ?? (shiftPressed ? 1.0 : nil),
               handle == .topLeft || handle == .topRight || handle == .bottomLeft || handle == .bottomRight {
                let targetH = min(candidate.height, maxH - candidate.minY)
                let adjustedW = min(targetH * aspect, maxW - candidate.minX)
                let adjustedH = adjustedW / aspect
                candidate.size = CGSize(width: max(12, adjustedW), height: max(12, adjustedH))
            }
            uiState.draftCropRect = candidate
        case .moveSelected(let initialItem):
            let delta = CGSize(width: currentPixel.x - startPixel.x, height: currentPixel.y - startPixel.y)
            session.updateAnnotationInPlace(initialItem.translated(by: delta))
        case .moveArrowEndpoint(let initialItem, let isStart):
            var updated = initialItem
            if isStart {
                updated.startPoint = currentPixel
            } else {
                updated.endPoint = currentPixel
            }
            session.updateAnnotationInPlace(updated)
        case .resizeRectHandle(let initialItem, let corner):
            let r = initialItem.rect
            let anchor: CGPoint
            switch corner {
            case .topLeft: anchor = CGPoint(x: r.maxX, y: r.maxY)
            case .topRight: anchor = CGPoint(x: r.minX, y: r.maxY)
            case .bottomLeft: anchor = CGPoint(x: r.maxX, y: r.minY)
            case .bottomRight: anchor = CGPoint(x: r.minX, y: r.minY)
            }
            var updated = initialItem
            updated.rect = CGRect(
                x: min(anchor.x, currentPixel.x),
                y: min(anchor.y, currentPixel.y),
                width: max(8, abs(currentPixel.x - anchor.x)),
                height: max(8, abs(currentPixel.y - anchor.y))
            )
            session.updateAnnotationInPlace(updated)
        case .resizeTextHandle(let initialItem, let initialBounds, let corner):
            let anchor: CGPoint
            switch corner {
            case .topLeft: anchor = CGPoint(x: initialBounds.maxX, y: initialBounds.maxY)
            case .topRight: anchor = CGPoint(x: initialBounds.minX, y: initialBounds.maxY)
            case .bottomLeft: anchor = CGPoint(x: initialBounds.maxX, y: initialBounds.minY)
            case .bottomRight: anchor = CGPoint(x: initialBounds.minX, y: initialBounds.minY)
            }
            let draggedW = max(32, abs(currentPixel.x - anchor.x))
            let draggedH = max(18, abs(currentPixel.y - anchor.y))
            let widthRatio = draggedW / max(1, initialBounds.width)
            let heightRatio = draggedH / max(1, initialBounds.height)
            let scaleRatio = max(widthRatio, heightRatio)
            let newFontSize = min(max(initialItem.effectiveTextFontSize * scaleRatio, 10), 120)
            let newBounds = AnnotationItem.textBounds(
                text: initialItem.text,
                origin: .zero,
                fontSize: newFontSize,
                weightStyle: initialItem.textWeightStyle,
                backgroundStyle: initialItem.textBackgroundStyle,
                cornerRadius: initialItem.textCornerRadius,
                paddingXRatio: initialItem.textPaddingXRatio,
                paddingYRatio: initialItem.textPaddingYRatio
            )
            var updated = initialItem
            updated.textFontSize = newFontSize
            switch corner {
            case .bottomRight:
                updated.startPoint = initialBounds.origin
            case .topRight:
                updated.startPoint = CGPoint(x: anchor.x, y: anchor.y - newBounds.height)
            case .bottomLeft:
                updated.startPoint = CGPoint(x: anchor.x - newBounds.width, y: anchor.y)
            case .topLeft:
                updated.startPoint = CGPoint(x: anchor.x - newBounds.width, y: anchor.y - newBounds.height)
            }
            session.updateAnnotationInPlace(updated)
        case .resizeTextEdge(let initialItem, let initialBounds, let edge):
            let baseLayout = initialItem.textLayout()
            let fontSize = max(10, initialItem.effectiveTextFontSize)
            var updated = initialItem
            switch edge {
            case .right:
                let desiredW = currentPixel.x - initialBounds.minX
                let desiredPadX = (desiredW - baseLayout.textSize.width) / 2
                let minR = AnnotationItem.minTextPaddingXRatio(backgroundStyle: initialItem.textBackgroundStyle, cornerRadius: initialItem.textCornerRadius)
                let clamped = min(max(desiredPadX / fontSize, minR), AnnotationItem.maxTextPaddingXRatio)
                updated.textPaddingXRatio = clamped
                updated.startPoint.x = initialBounds.minX
            case .left:
                let anchorX = initialBounds.maxX
                let desiredW = anchorX - currentPixel.x
                let desiredPadX = (desiredW - baseLayout.textSize.width) / 2
                let minR = AnnotationItem.minTextPaddingXRatio(backgroundStyle: initialItem.textBackgroundStyle, cornerRadius: initialItem.textCornerRadius)
                let clamped = min(max(desiredPadX / fontSize, minR), AnnotationItem.maxTextPaddingXRatio)
                updated.textPaddingXRatio = clamped
                let newBounds = updated.boundingRect
                updated.startPoint.x = anchorX - newBounds.width
            case .bottom:
                let desiredH = currentPixel.y - initialBounds.minY
                let desiredPadY = (desiredH - baseLayout.textSize.height) / 2
                let clamped = min(max(desiredPadY / fontSize, AnnotationItem.minTextPaddingYRatio), AnnotationItem.maxTextPaddingYRatio)
                updated.textPaddingYRatio = clamped
                updated.startPoint.y = initialBounds.minY
            case .top:
                let anchorY = initialBounds.maxY
                let desiredH = anchorY - currentPixel.y
                let desiredPadY = (desiredH - baseLayout.textSize.height) / 2
                let clamped = min(max(desiredPadY / fontSize, AnnotationItem.minTextPaddingYRatio), AnnotationItem.maxTextPaddingYRatio)
                updated.textPaddingYRatio = clamped
                let newBounds = updated.boundingRect
                updated.startPoint.y = anchorY - newBounds.height
            }
            session.updateAnnotationInPlace(updated)
        case .panCanvas:
            let startView = uiState.dragStartViewPoint ?? value.startLocation
            session.panOffset = CGSize(
                width: uiState.dragInitialPan.width + (value.location.x - startView.x),
                height: uiState.dragInitialPan.height + (value.location.y - startView.y)
            )
        }
    }

    func handleCanvasDragEnded(
        value: DragGesture.Value,
        mapper: CanvasCoordinateMapper,
        zoomScale: CGFloat,
        isEditingCrop: Bool
    ) {
        PointerCursorNSView.activeDragCursor = nil
        let endPixel = mapper.viewPointToImagePixel(value.location)
        let dragDistance = hypot(value.location.x - value.startLocation.x, value.location.y - value.startLocation.y)

        switch uiState.dragMode {
        case .placeTap:
            if dragDistance < 4 {
                if session.activeTool == .step {
                    session.addStepBadge(at: endPixel)
                } else if session.activeTool == .text {
                    session.beginTextCallout(at: endPixel)
                }
            }
        case .drawNew:
            if let draft = uiState.draftAnnotation, isMeaningfulAnnotation(draft) {
                session.addAnnotation(draft)
            }
        case .drawCrop, .moveCrop, .resizeCropHandle:
            if let crop = uiState.draftCropRect, crop.width >= 12, crop.height >= 12 {
                session.setCropRect(crop)
            }
        case .moveSelected(let initialItem):
            if let before = uiState.dragInitialAnnotations {
                let after = session.annotations
                session.commitMutationSnapshot(before: before, after: after)
            }
            if dragDistance < 4 && initialItem.kind == .text {
                let now = ProcessInfo.processInfo.systemUptime
                if uiState.lastTapAnnotationID == initialItem.id && (now - uiState.lastTapTimestamp) <= 0.4 {
                    uiState.lastTapAnnotationID = nil
                    session.beginEditingTextAnnotation(id: initialItem.id)
                } else {
                    uiState.lastTapAnnotationID = initialItem.id
                    uiState.lastTapTimestamp = now
                }
            } else {
                uiState.lastTapAnnotationID = nil
            }
        case .resizeRectHandle, .moveArrowEndpoint, .resizeTextEdge:
            uiState.lastTapAnnotationID = nil
            if let before = uiState.dragInitialAnnotations {
                let after = session.annotations
                session.commitMutationSnapshot(before: before, after: after)
            }
        case .resizeTextHandle(let initialItem, _, _):
            uiState.lastTapAnnotationID = nil
            if let before = uiState.dragInitialAnnotations {
                let after = session.annotations
                session.commitMutationSnapshot(before: before, after: after)
            }
            if let resized = session.annotations.first(where: { $0.id == initialItem.id }) {
                session.toolPresets.text.fontSize = resized.effectiveTextFontSize
                session.onPresetsChanged?(session.toolPresets, session.activeTool)
            }
        case .none, .panCanvas:
            uiState.lastTapAnnotationID = nil
        }

        uiState.draftAnnotation = nil
        uiState.draftCropRect = nil
        uiState.dragStartPixel = nil
        uiState.dragStartViewPoint = nil
        uiState.dragInitialAnnotations = nil
        uiState.dragMode = .none

        uiState.lastHoverViewPoint = value.location
        updateHoverAndCursor(
            at: value.location,
            mapper: mapper,
            zoomScale: zoomScale,
            isEditingCrop: isEditingCrop
        )
        if let keyWindow = NSApp.keyWindow {
            PointerCursorNSView.syncCursor(in: keyWindow)
        }
    }

    func cancelInFlightDrag() {
        PointerCursorNSView.activeDragCursor = nil
        uiState.draftAnnotation = nil
        uiState.draftCropRect = nil
        uiState.dragStartPixel = nil
        uiState.dragStartViewPoint = nil
        uiState.dragInitialAnnotations = nil
        uiState.dragMode = .none
    }

    func constrainedRect(
        start: CGPoint,
        current: CGPoint,
        aspectRatio: CGFloat?,
        maxSize: CGSize? = nil
    ) -> CGRect {
        let dx = current.x - start.x
        let dy = current.y - start.y
        var w = abs(dx)
        var h = abs(dy)
        if let ratio = aspectRatio, ratio > 0 {
            if w / max(1, h) > ratio {
                h = w / ratio
            } else {
                w = h * ratio
            }
        }
        let endX = start.x + (dx >= 0 ? w : -w)
        let endY = start.y + (dy >= 0 ? h : -h)
        var result = CGRect(
            x: min(start.x, endX),
            y: min(start.y, endY),
            width: w,
            height: h
        )
        if let maxSize {
            result = result.intersection(CGRect(origin: .zero, size: maxSize))
        }
        return result
    }

    func makeDraftAnnotation(
        start: CGPoint,
        current: CGPoint,
        previous: AnnotationItem?,
        shiftPressed: Bool = false
    ) -> AnnotationItem {
        let rect = constrainedRect(
            start: start,
            current: current,
            aspectRatio: shiftPressed ? 1.0 : nil
        )
        switch session.activeTool {
        case .arrow:
            let preset = session.toolPresets.arrow
            var endPoint = current
            if shiftPressed {
                let dx = current.x - start.x
                let dy = current.y - start.y
                let dist = hypot(dx, dy)
                let snapped = (atan2(dy, dx) / (.pi / 4)).rounded() * (.pi / 4)
                endPoint = CGPoint(x: start.x + cos(snapped) * dist, y: start.y + sin(snapped) * dist)
            }
            return AnnotationItem(
                kind: .arrow,
                startPoint: start,
                endPoint: endPoint,
                color: preset.color,
                strokeWidth: preset.strokeWidth,
                arrowStyle: preset.style,
                dashStyle: preset.dashStyle
            )
        case .rectangle:
            let preset = session.toolPresets.rectangle
            return AnnotationItem(
                kind: .rectangle,
                rect: rect,
                color: preset.color,
                strokeWidth: preset.strokeWidth,
                dashStyle: preset.dashStyle,
                fillStyle: preset.fillStyle,
                cornerRadius: preset.cornerRadius
            )
        case .ellipse:
            let preset = session.toolPresets.ellipse
            return AnnotationItem(
                kind: .ellipse,
                rect: rect,
                color: preset.color,
                strokeWidth: preset.strokeWidth,
                dashStyle: preset.dashStyle,
                fillStyle: preset.fillStyle
            )
        case .highlighter:
            let preset = session.toolPresets.highlighter
            if preset.mode == .box {
                return AnnotationItem(
                    kind: .highlighter,
                    rect: rect,
                    color: preset.color,
                    strokeWidth: preset.strokeWidth,
                    highlighterMode: .box,
                    highlighterOpacity: preset.opacity
                )
            }
            let targetPoint: CGPoint
            if shiftPressed {
                if abs(current.x - start.x) >= abs(current.y - start.y) {
                    targetPoint = CGPoint(x: current.x, y: start.y)
                } else {
                    targetPoint = CGPoint(x: start.x, y: current.y)
                }
            } else {
                targetPoint = current
            }
            var pts = previous?.points ?? [start]
            if let last = pts.last, hypot(targetPoint.x - last.x, targetPoint.y - last.y) >= 3 {
                pts.append(targetPoint)
            }
            return AnnotationItem(
                kind: .highlighter,
                points: pts,
                color: preset.color,
                strokeWidth: preset.strokeWidth,
                highlighterMode: .freehand,
                highlighterOpacity: preset.opacity
            )
        case .redact:
            let preset = session.toolPresets.redact
            return AnnotationItem(
                kind: .redact,
                rect: rect,
                color: .black,
                strokeWidth: 4,
                redactStyle: preset.style,
                redactStrength: preset.strength,
                redactSolidColor: preset.solidColor
            )
        default:
            return AnnotationItem(kind: .rectangle, rect: rect)
        }
    }

    func isMeaningfulAnnotation(_ item: AnnotationItem) -> Bool {
        switch item.kind {
        case .arrow:
            return hypot(item.endPoint.x - item.startPoint.x, item.endPoint.y - item.startPoint.y) >= 6
        case .rectangle, .ellipse, .redact:
            return item.rect.width >= 6 && item.rect.height >= 6
        case .highlighter:
            if item.highlighterMode == .box {
                return item.rect.width >= 6 && item.rect.height >= 6
            }
            return item.points.count >= 2
        case .step, .text:
            return true
        }
    }

    func refreshPixelatedCacheIfNeeded() {
        let filteredKeys = session.annotations
            .filter { $0.kind == .redact && $0.redactStyle != .solidBlack }
            .map {
                QuickScreenshotEditorUIState.FilteredRedactCacheKey(
                    rect: $0.rect,
                    style: $0.redactStyle,
                    strength: $0.redactStrength,
                    solidColor: $0.redactSolidColor
                )
            }
        guard filteredKeys != uiState.cachedPixelateKey || uiState.cachedPixelatedImage == nil else { return }
        uiState.cachedPixelateKey = filteredKeys
        guard let base = session.baseImage else {
            uiState.cachedPixelatedImage = nil
            return
        }
        if filteredKeys.isEmpty {
            uiState.cachedPixelatedImage = base
        } else {
            uiState.cachedPixelatedImage = ScreenshotRenderer.renderBaseWithFilteredRedactions(
                baseImage: base,
                annotations: session.annotations
            ) ?? base
        }
    }
}
