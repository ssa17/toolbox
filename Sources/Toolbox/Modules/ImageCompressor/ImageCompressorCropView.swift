import AppKit
import CoreGraphics
import ImageIO
import SwiftUI

enum CropAspectPreset: String, CaseIterable, Identifiable {
    case free = "Free"
    case square = "1:1"
    case fourFive = "4:5"
    case twoThree = "2:3"
    case threeFour = "3:4"
    case threeTwo = "3:2"
    case sixteenNine = "16:9"
    case nineSixteen = "9:16"
    case twentyOneNine = "21:9"
    case custom = "Custom"

    var id: String { rawValue }

    var helpText: String {
        switch self {
        case .free: return "Free-form crop — drag any edge"
        case .square: return "Square crop (1:1) — profiles & avatars"
        case .fourFive: return "Portrait crop (4:5) — social feed posts"
        case .twoThree: return "Portrait crop (2:3) — prints & editorial"
        case .threeFour: return "Portrait crop (3:4) — photos & prints"
        case .threeTwo: return "Landscape crop (3:2) — classic photos"
        case .sixteenNine: return "Widescreen crop (16:9) — YouTube & presentations"
        case .nineSixteen: return "Vertical crop (9:16) — Stories & short video"
        case .twentyOneNine: return "Ultrawide crop (21:9) — banners & cinemas"
        case .custom: return "Custom pixel crop — enter W × H"
        }
    }

    var ratio: CGFloat? {
        switch self {
        case .free, .custom: return nil
        case .square: return 1.0
        case .fourFive: return 4.0 / 5.0
        case .twoThree: return 2.0 / 3.0
        case .threeFour: return 3.0 / 4.0
        case .threeTwo: return 3.0 / 2.0
        case .sixteenNine: return 16.0 / 9.0
        case .nineSixteen: return 9.0 / 16.0
        case .twentyOneNine: return 21.0 / 9.0
        }
    }
}

private enum CropDragHandle: Equatable {
    case none
    case move
    case topLeft
    case topRight
    case bottomLeft
    case bottomRight
    case topEdge
    case bottomEdge
    case leftEdge
    case rightEdge
}

@MainActor
private final class ImageCompressorCropLocalState: ObservableObject {
    @Published var uprightImage: CGImage?
    @Published var transformedPreviewNSImage: NSImage?
    @Published var transformedPixelSize: CGSize = .zero
    @Published var activeCropRect: CGRect = .zero
    @Published var selectedPreset: CropAspectPreset = .free
    @Published var customWidthText: String = "1200"
    @Published var customHeightText: String = "800"

    var activeHandle: CropDragHandle = .none
    var dragStartCropRect: CGRect = .zero
}

struct ImageCompressorCropView: View {
    @ObservedObject var module: ImageCompressorModule
    @ObservedObject var uiState: ImageCompressorPopoverUIState
    @ObservedObject var batchRunner: ImageCompressorBatchRunner
    let item: ImageBatchItem
    let onBack: () -> Void

    @StateObject private var localState = ImageCompressorCropLocalState()

    var body: some View {
        VStack(spacing: 0) {
            topBar
            Divider().opacity(0.6)
            aspectPresetBar
            Divider().opacity(0.4)
            cropCanvasArea
            Divider().opacity(0.6)
            bottomBar
        }
        .onAppear {
            loadUprightImage()
            wireKeyboardHandlers()
        }
        .onDisappear {
            module.cropNudgeHandler = nil
            module.cropApplyHandler = nil
        }
        .onChange(of: item.transform.normalizedQuarterTurns) { _, _ in
            refreshTransformedPreview(resetCropToFull: true)
        }
        .onChange(of: item.transform.flipHorizontal) { _, _ in
            refreshTransformedPreview(resetCropToFull: true)
        }
        .onChange(of: item.transform.flipVertical) { _, _ in
            refreshTransformedPreview(resetCropToFull: true)
        }
    }

    // MARK: - Top Toolbar

    private var topBar: some View {
        HStack(spacing: 8) {
            Button {
                onBack()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left")
                    Text("Batch")
                }
                .toolboxFont(.caption.weight(.semibold))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help("Back to the batch list")
            .pointerCursor()

            Text(item.displayName)
                .toolboxFont(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)

            Spacer()

            HStack(spacing: 4) {
                toolButton("rotate.left", help: "Rotate 90° CCW") {
                    var next = item.transform
                    next.rotationQuarterTurns = (next.normalizedQuarterTurns + 3) % 4
                    next.cropRect = nil
                    batchRunner.pushTransform(next, for: item.id, options: uiState.currentOptions())
                }
                toolButton("rotate.right", help: "Rotate 90° CW") {
                    var next = item.transform
                    next.rotationQuarterTurns = (next.normalizedQuarterTurns + 1) % 4
                    next.cropRect = nil
                    batchRunner.pushTransform(next, for: item.id, options: uiState.currentOptions())
                }
                toolButton("arrow.left.and.right.righttriangle.left.righttriangle.right", help: "Flip Horizontal") {
                    var next = item.transform
                    next.flipHorizontal.toggle()
                    next.cropRect = nil
                    batchRunner.pushTransform(next, for: item.id, options: uiState.currentOptions())
                }
                toolButton("arrow.up.and.down.righttriangle.up.righttriangle.down", help: "Flip Vertical") {
                    var next = item.transform
                    next.flipVertical.toggle()
                    next.cropRect = nil
                    batchRunner.pushTransform(next, for: item.id, options: uiState.currentOptions())
                }

                Divider().frame(height: 16).padding(.horizontal, 2)

                toolButton("arrow.uturn.backward", help: "Undo (⌘Z)", disabled: !item.undoStack.canUndo) {
                    batchRunner.undoTransform(for: item.id, options: uiState.currentOptions())
                    if let existing = item.undoStack.current.cropRect {
                        localState.activeCropRect = existing
                    }
                }
                toolButton("arrow.uturn.forward", help: "Redo (⇧⌘Z)", disabled: !item.undoStack.canRedo) {
                    batchRunner.redoTransform(for: item.id, options: uiState.currentOptions())
                    if let existing = item.undoStack.current.cropRect {
                        localState.activeCropRect = existing
                    }
                }
                toolButton("arrow.counterclockwise", help: "Reset All (⌘0)", disabled: !item.undoStack.canReset) {
                    batchRunner.resetTransform(for: item.id, options: uiState.currentOptions())
                    localState.selectedPreset = .free
                    refreshTransformedPreview(resetCropToFull: true)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private func toolButton(
        _ symbol: String,
        help: String,
        disabled: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .toolboxFont(.caption.weight(.semibold))
                .frame(width: 24, height: 22)
                .background(Color.primary.opacity(disabled ? 0.03 : 0.08), in: RoundedRectangle(cornerRadius: 5))
                .foregroundStyle(disabled ? .tertiary : .primary)
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .help(help)
        .pointerCursor(!disabled)
    }

    // MARK: - Aspect Ratio Bar

    private var aspectPresetBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 5) {
                ForEach(CropAspectPreset.allCases) { preset in
                    let isSelected = localState.selectedPreset == preset
                    Button {
                        localState.selectedPreset = preset
                        applyAspectPreset(preset)
                    } label: {
                        Text(preset.rawValue)
                            .toolboxFont(.caption2.weight(.semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(
                                isSelected ? Color.teal.opacity(0.24) : Color.primary.opacity(0.06),
                                in: Capsule()
                            )
                            .overlay(
                                Capsule().strokeBorder(
                                    isSelected ? Color.teal.opacity(0.55) : Color.primary.opacity(0.10),
                                    lineWidth: 0.75
                                )
                            )
                            .foregroundStyle(isSelected ? .teal : .primary)
                    }
                    .buttonStyle(.plain)
                    .help(preset.helpText)
                    .pointerCursor()
                }

                if localState.selectedPreset == .custom {
                    HStack(spacing: 4) {
                        TextField("W", text: $localState.customWidthText)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 52)
                        Text("×")
                            .toolboxFont(.caption2)
                            .foregroundStyle(.secondary)
                        TextField("H", text: $localState.customHeightText)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 52)
                        Button("Set") {
                            applyCustomPixelCrop()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .pointerCursor()
                    }
                    .padding(.leading, 4)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
        }
    }

    // MARK: - Interactive Crop Canvas

    private var cropCanvasArea: some View {
        GeometryReader { geo in
            let imageRect = fittedRect(for: localState.transformedPixelSize, in: geo.size.insetBy(dx: 18, dy: 18))
            ZStack {
                Color.black.opacity(0.32)

                if let preview = localState.transformedPreviewNSImage, imageRect.width > 1, imageRect.height > 1 {
                    Image(nsImage: preview)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: imageRect.width, height: imageRect.height)
                        .position(x: imageRect.midX, y: imageRect.midY)

                    let viewCrop = pixelToViewRect(localState.activeCropRect, imageRect: imageRect, pixelSize: localState.transformedPixelSize)

                    // Dimmed scrim outside the active crop rectangle
                    Path { path in
                        path.addRect(imageRect)
                        path.addRect(viewCrop)
                    }
                    .fill(Color.black.opacity(0.54), style: FillStyle(eoFill: true))
                    .allowsHitTesting(false)

                    // Rule-of-thirds + crop border
                    ZStack {
                        Rectangle()
                            .strokeBorder(Color.teal, lineWidth: 1.75)

                        // Rule of thirds lines
                        Path { p in
                            let w = viewCrop.width
                            let h = viewCrop.height
                            p.move(to: CGPoint(x: w / 3, y: 0))
                            p.addLine(to: CGPoint(x: w / 3, y: h))
                            p.move(to: CGPoint(x: 2 * w / 3, y: 0))
                            p.addLine(to: CGPoint(x: 2 * w / 3, y: h))
                            p.move(to: CGPoint(x: 0, y: h / 3))
                            p.addLine(to: CGPoint(x: w, y: h / 3))
                            p.move(to: CGPoint(x: 0, y: 2 * h / 3))
                            p.addLine(to: CGPoint(x: w, y: 2 * h / 3))
                        }
                        .stroke(Color.white.opacity(0.32), lineWidth: 0.75)
                    }
                    .frame(width: max(2, viewCrop.width), height: max(2, viewCrop.height))
                    .position(x: viewCrop.midX, y: viewCrop.midY)
                    .allowsHitTesting(false)

                    // Corner handle dots
                    ForEach(handlePositions(for: viewCrop), id: \.0) { _, pt in
                        Circle()
                            .fill(Color.white)
                            .frame(width: 9, height: 9)
                            .overlay(Circle().strokeBorder(Color.teal, lineWidth: 1.5))
                            .position(pt)
                            .allowsHitTesting(false)
                    }

                    // Transparent gesture overlay covering imageRect
                    Color.clear
                        .contentShape(Rectangle())
                        .frame(width: geo.size.width, height: geo.size.height)
                        .gesture(
                            DragGesture(minimumDistance: 1)
                                .onChanged { value in
                                    handleCropDrag(value: value, imageRect: imageRect)
                                }
                                .onEnded { _ in
                                    localState.activeHandle = .none
                                    commitCurrentCropRect()
                                }
                        )
                        .pointerCursor()
                } else {
                    ProgressView()
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Bottom Bar

    private var bottomBar: some View {
        HStack(spacing: 8) {
            let outW = max(1, Int(localState.activeCropRect.width.rounded()))
            let outH = max(1, Int(localState.activeCropRect.height.rounded()))
            let estBytes = item.result.map { ImageCompressorModule.formatBytes($0.outputByteCount) }

            VStack(alignment: .leading, spacing: 1) {
                Text("\(outW) × \(outH) px")
                    .toolboxFont(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(.primary)
                if let estBytes {
                    Text("Est. \(estBytes)")
                        .toolboxFont(.caption2.monospacedDigit())
                        .foregroundStyle(.teal)
                }
            }

            Spacer()

            Button {
                commitCurrentCropRect()
                module.saveItemToFolder(id: item.id)
            } label: {
                Label("Save…", systemImage: "square.and.arrow.down")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help("Save the cropped image to a folder")
            .pointerCursor()

            Button {
                commitCurrentCropRect()
                _ = module.copyItemToClipboard(id: item.id)
            } label: {
                Label("Copy", systemImage: "doc.on.clipboard")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help("Copy the cropped image to the clipboard")
            .pointerCursor()

            Button {
                commitCurrentCropRect()
                onBack()
            } label: {
                Label("Apply Crop", systemImage: "checkmark")
            }
            .buttonStyle(.toolboxProminent(.teal))
            .controlSize(.small)
            .help("Apply this crop and return to the batch")
            .pointerCursor()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
    }

    // MARK: - Image Loading & Geometry

    private func loadUprightImage() {
        guard let data = try? item.loadInputData(),
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let cg = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            return
        }
        let props = (CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]) ?? [:]
        let orientation = (props[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
        if orientation != 1 {
            let ci = CIImage(cgImage: cg).oriented(forExifOrientation: Int32(orientation))
            let extent = ci.extent.integral
            let translated = ci.transformed(by: CGAffineTransform(translationX: -extent.origin.x, y: -extent.origin.y))
            let srgb = CGColorSpace(name: CGColorSpace.sRGB)!
            if let baked = CIContext().createCGImage(translated, from: CGRect(origin: .zero, size: extent.size), format: .RGBA8, colorSpace: srgb) {
                localState.uprightImage = baked
            } else {
                localState.uprightImage = cg
            }
        } else {
            localState.uprightImage = cg
        }
        refreshTransformedPreview(resetCropToFull: item.transform.cropRect == nil)
    }

    private func refreshTransformedPreview(resetCropToFull: Bool) {
        guard let upright = localState.uprightImage else { return }
        let t = item.transform
        let turns = t.normalizedQuarterTurns
        let outW = (turns % 2 == 1) ? upright.height : upright.width
        let outH = (turns % 2 == 1) ? upright.width : upright.height

        let srgb = CGColorSpace(name: CGColorSpace.sRGB)!
        if let ctx = CGContext(
            data: nil,
            width: outW,
            height: outH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: srgb,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) {
            ctx.interpolationQuality = .high
            if t.flipHorizontal {
                ctx.translateBy(x: CGFloat(outW), y: 0)
                ctx.scaleBy(x: -1, y: 1)
            }
            if t.flipVertical {
                ctx.translateBy(x: 0, y: CGFloat(outH))
                ctx.scaleBy(x: 1, y: -1)
            }
            switch turns {
            case 1:
                ctx.translateBy(x: 0, y: CGFloat(outH))
                ctx.rotate(by: -.pi / 2)
            case 2:
                ctx.translateBy(x: CGFloat(outW), y: CGFloat(outH))
                ctx.rotate(by: .pi)
            case 3:
                ctx.translateBy(x: CGFloat(outW), y: 0)
                ctx.rotate(by: .pi / 2)
            default:
                break
            }
            ctx.draw(upright, in: CGRect(x: 0, y: 0, width: upright.width, height: upright.height))
            if let rendered = ctx.makeImage() {
                localState.transformedPreviewNSImage = NSImage(cgImage: rendered, size: NSSize(width: outW, height: outH))
            }
        }

        let newSize = CGSize(width: outW, height: outH)
        localState.transformedPixelSize = newSize
        if resetCropToFull {
            localState.activeCropRect = CGRect(origin: .zero, size: newSize)
        } else if let existing = item.transform.cropRect {
            localState.activeCropRect = clampCropRect(existing, bounds: newSize)
        } else {
            localState.activeCropRect = CGRect(origin: .zero, size: newSize)
        }
    }

    private func wireKeyboardHandlers() {
        module.cropNudgeHandler = { dx, dy in
            guard localState.transformedPixelSize.width > 0 else { return }
            var moved = localState.activeCropRect
            moved.origin.x = min(max(0, moved.origin.x + dx), localState.transformedPixelSize.width - moved.width)
            moved.origin.y = min(max(0, moved.origin.y + dy), localState.transformedPixelSize.height - moved.height)
            localState.activeCropRect = moved
            commitCurrentCropRect()
        }
        module.cropApplyHandler = {
            commitCurrentCropRect()
            onBack()
        }
    }

    private func commitCurrentCropRect() {
        guard localState.transformedPixelSize.width > 0, localState.transformedPixelSize.height > 0 else { return }
        let full = CGRect(origin: .zero, size: localState.transformedPixelSize)
        let clamped = clampCropRect(localState.activeCropRect, bounds: localState.transformedPixelSize)
        let isFull = abs(clamped.origin.x) < 1 && abs(clamped.origin.y) < 1
            && abs(clamped.width - full.width) < 1 && abs(clamped.height - full.height) < 1
        var next = item.transform
        next.cropRect = isFull ? nil : clamped
        batchRunner.pushTransform(next, for: item.id, options: uiState.currentOptions())
    }

    private func applyAspectPreset(_ preset: CropAspectPreset) {
        guard localState.transformedPixelSize.width > 1, localState.transformedPixelSize.height > 1 else { return }
        if preset == .free {
            localState.activeCropRect = CGRect(origin: .zero, size: localState.transformedPixelSize)
            commitCurrentCropRect()
            return
        }
        if preset == .custom {
            applyCustomPixelCrop()
            return
        }
        guard let targetRatio = preset.ratio else { return }
        let imgW = localState.transformedPixelSize.width
        let imgH = localState.transformedPixelSize.height
        let imgRatio = imgW / imgH
        let cropW: CGFloat
        let cropH: CGFloat
        if imgRatio > targetRatio {
            cropH = imgH
            cropW = (cropH * targetRatio).rounded()
        } else {
            cropW = imgW
            cropH = (cropW / targetRatio).rounded()
        }
        let originX = ((imgW - cropW) / 2).rounded()
        let originY = ((imgH - cropH) / 2).rounded()
        localState.activeCropRect = clampCropRect(CGRect(x: originX, y: originY, width: cropW, height: cropH), bounds: localState.transformedPixelSize)
        commitCurrentCropRect()
    }

    private func applyCustomPixelCrop() {
        guard localState.transformedPixelSize.width > 0 else { return }
        let w = CGFloat(Int(localState.customWidthText.trimmingCharacters(in: .whitespacesAndNewlines)) ?? Int(localState.transformedPixelSize.width))
        let h = CGFloat(Int(localState.customHeightText.trimmingCharacters(in: .whitespacesAndNewlines)) ?? Int(localState.transformedPixelSize.height))
        let clampedW = min(max(16, w), localState.transformedPixelSize.width)
        let clampedH = min(max(16, h), localState.transformedPixelSize.height)
        let originX = ((localState.transformedPixelSize.width - clampedW) / 2).rounded()
        let originY = ((localState.transformedPixelSize.height - clampedH) / 2).rounded()
        localState.activeCropRect = CGRect(x: originX, y: originY, width: clampedW, height: clampedH)
        commitCurrentCropRect()
    }

    private func handleCropDrag(value: DragGesture.Value, imageRect: CGRect) {
        guard imageRect.width > 1, imageRect.height > 1, localState.transformedPixelSize.width > 1 else { return }
        let viewCrop = pixelToViewRect(localState.activeCropRect, imageRect: imageRect, pixelSize: localState.transformedPixelSize)

        if localState.activeHandle == .none {
            localState.dragStartCropRect = localState.activeCropRect
            localState.activeHandle = hitTestHandle(at: value.startLocation, cropViewRect: viewCrop)
        }

        let scaleX = localState.transformedPixelSize.width / imageRect.width
        let scaleY = localState.transformedPixelSize.height / imageRect.height
        let dx = value.translation.width * scaleX
        let dy = value.translation.height * scaleY

        let dragStartCropRect = localState.dragStartCropRect
        var next = dragStartCropRect
        let minSide: CGFloat = 16

        switch localState.activeHandle {
        case .move:
            next.origin.x = min(max(0, dragStartCropRect.origin.x + dx), localState.transformedPixelSize.width - dragStartCropRect.width)
            next.origin.y = min(max(0, dragStartCropRect.origin.y + dy), localState.transformedPixelSize.height - dragStartCropRect.height)
        case .topLeft:
            let newX = min(max(0, dragStartCropRect.origin.x + dx), dragStartCropRect.maxX - minSide)
            let newY = min(max(0, dragStartCropRect.origin.y + dy), dragStartCropRect.maxY - minSide)
            next = CGRect(x: newX, y: newY, width: dragStartCropRect.maxX - newX, height: dragStartCropRect.maxY - newY)
        case .topRight:
            let newMaxX = max(dragStartCropRect.minX + minSide, min(localState.transformedPixelSize.width, dragStartCropRect.maxX + dx))
            let newY = min(max(0, dragStartCropRect.origin.y + dy), dragStartCropRect.maxY - minSide)
            next = CGRect(x: dragStartCropRect.minX, y: newY, width: newMaxX - dragStartCropRect.minX, height: dragStartCropRect.maxY - newY)
        case .bottomLeft:
            let newX = min(max(0, dragStartCropRect.origin.x + dx), dragStartCropRect.maxX - minSide)
            let newMaxY = max(dragStartCropRect.minY + minSide, min(localState.transformedPixelSize.height, dragStartCropRect.maxY + dy))
            next = CGRect(x: newX, y: dragStartCropRect.minY, width: dragStartCropRect.maxX - newX, height: newMaxY - dragStartCropRect.minY)
        case .bottomRight:
            let newMaxX = max(dragStartCropRect.minX + minSide, min(localState.transformedPixelSize.width, dragStartCropRect.maxX + dx))
            let newMaxY = max(dragStartCropRect.minY + minSide, min(localState.transformedPixelSize.height, dragStartCropRect.maxY + dy))
            next = CGRect(x: dragStartCropRect.minX, y: dragStartCropRect.minY, width: newMaxX - dragStartCropRect.minX, height: newMaxY - dragStartCropRect.minY)
        case .topEdge:
            let newY = min(max(0, dragStartCropRect.origin.y + dy), dragStartCropRect.maxY - minSide)
            next = CGRect(x: dragStartCropRect.minX, y: newY, width: dragStartCropRect.width, height: dragStartCropRect.maxY - newY)
        case .bottomEdge:
            let newMaxY = max(dragStartCropRect.minY + minSide, min(localState.transformedPixelSize.height, dragStartCropRect.maxY + dy))
            next = CGRect(x: dragStartCropRect.minX, y: dragStartCropRect.minY, width: dragStartCropRect.width, height: newMaxY - dragStartCropRect.minY)
        case .leftEdge:
            let newX = min(max(0, dragStartCropRect.origin.x + dx), dragStartCropRect.maxX - minSide)
            next = CGRect(x: newX, y: dragStartCropRect.minY, width: dragStartCropRect.maxX - newX, height: dragStartCropRect.height)
        case .rightEdge:
            let newMaxX = max(dragStartCropRect.minX + minSide, min(localState.transformedPixelSize.width, dragStartCropRect.maxX + dx))
            next = CGRect(x: dragStartCropRect.minX, y: dragStartCropRect.minY, width: newMaxX - dragStartCropRect.minX, height: dragStartCropRect.height)
        case .none:
            break
        }

        if let ratio = localState.selectedPreset.ratio, localState.activeHandle != .move, localState.activeHandle != .none {
            let imgW = localState.transformedPixelSize.width
            let imgH = localState.transformedPixelSize.height
            switch localState.activeHandle {
            case .topEdge, .bottomEdge:
                // Vertical drag: height is primary, width follows the ratio.
                let draggedHeight = next.height
                let newWidth = max(minSide, (draggedHeight * ratio).rounded())
                next.size = CGSize(width: newWidth, height: draggedHeight)
                // Keep the opposite horizontal edge anchored; center horizontally.
                let centerX = dragStartCropRect.midX
                next.origin.x = min(max(0, centerX - newWidth / 2), imgW - newWidth)
                if localState.activeHandle == .topEdge {
                    next.origin.y = dragStartCropRect.maxY - draggedHeight
                } else {
                    next.origin.y = dragStartCropRect.minY
                }
            case .leftEdge, .rightEdge:
                // Horizontal drag: width is primary, height follows the ratio.
                let draggedWidth = next.width
                let newHeight = max(minSide, (draggedWidth / ratio).rounded())
                next.size = CGSize(width: draggedWidth, height: newHeight)
                // Keep the opposite vertical edge anchored; center vertically.
                let centerY = dragStartCropRect.midY
                next.origin.y = min(max(0, centerY - newHeight / 2), imgH - newHeight)
                if localState.activeHandle == .leftEdge {
                    next.origin.x = dragStartCropRect.maxX - draggedWidth
                } else {
                    next.origin.x = dragStartCropRect.minX
                }
            default:
                let lockedHeight = (next.width / ratio).rounded()
                if next.minY + lockedHeight <= imgH {
                    next.size.height = max(minSide, lockedHeight)
                } else {
                    next.size.height = imgH - next.minY
                    next.size.width = max(minSide, (next.size.height * ratio).rounded())
                }
            }
        }

        localState.activeCropRect = clampCropRect(next, bounds: localState.transformedPixelSize)
    }

    private func hitTestHandle(at point: CGPoint, cropViewRect: CGRect) -> CropDragHandle {
        let r: CGFloat = 14
        if hypot(point.x - cropViewRect.minX, point.y - cropViewRect.minY) <= r { return .topLeft }
        if hypot(point.x - cropViewRect.maxX, point.y - cropViewRect.minY) <= r { return .topRight }
        if hypot(point.x - cropViewRect.minX, point.y - cropViewRect.maxY) <= r { return .bottomLeft }
        if hypot(point.x - cropViewRect.maxX, point.y - cropViewRect.maxY) <= r { return .bottomRight }
        if abs(point.y - cropViewRect.minY) <= r && point.x >= cropViewRect.minX && point.x <= cropViewRect.maxX { return .topEdge }
        if abs(point.y - cropViewRect.maxY) <= r && point.x >= cropViewRect.minX && point.x <= cropViewRect.maxX { return .bottomEdge }
        if abs(point.x - cropViewRect.minX) <= r && point.y >= cropViewRect.minY && point.y <= cropViewRect.maxY { return .leftEdge }
        if abs(point.x - cropViewRect.maxX) <= r && point.y >= cropViewRect.minY && point.y <= cropViewRect.maxY { return .rightEdge }
        if cropViewRect.contains(point) { return .move }
        return .none
    }

    private func handlePositions(for rect: CGRect) -> [(String, CGPoint)] {
        [
            ("tl", CGPoint(x: rect.minX, y: rect.minY)),
            ("tr", CGPoint(x: rect.maxX, y: rect.minY)),
            ("bl", CGPoint(x: rect.minX, y: rect.maxY)),
            ("br", CGPoint(x: rect.maxX, y: rect.maxY))
        ]
    }

    private func fittedRect(for pixelSize: CGSize, in container: CGSize) -> CGRect {
        guard pixelSize.width > 0, pixelSize.height > 0, container.width > 0, container.height > 0 else {
            return .zero
        }
        let scale = min(container.width / pixelSize.width, container.height / pixelSize.height)
        let w = pixelSize.width * scale
        let h = pixelSize.height * scale
        let originX = (container.width - w) / 2 + 18
        let originY = (container.height - h) / 2 + 18
        return CGRect(x: originX, y: originY, width: w, height: h)
    }

    private func pixelToViewRect(_ pixelRect: CGRect, imageRect: CGRect, pixelSize: CGSize) -> CGRect {
        guard pixelSize.width > 0, pixelSize.height > 0 else { return imageRect }
        let sx = imageRect.width / pixelSize.width
        let sy = imageRect.height / pixelSize.height
        return CGRect(
            x: imageRect.minX + pixelRect.origin.x * sx,
            y: imageRect.minY + pixelRect.origin.y * sy,
            width: pixelRect.width * sx,
            height: pixelRect.height * sy
        )
    }

    private func clampCropRect(_ rect: CGRect, bounds: CGSize) -> CGRect {
        let x = max(0, min(bounds.width - 16, rect.origin.x.rounded()))
        let y = max(0, min(bounds.height - 16, rect.origin.y.rounded()))
        let w = max(16, min(bounds.width - x, rect.width.rounded()))
        let h = max(16, min(bounds.height - y, rect.height.rounded()))
        return CGRect(x: x, y: y, width: w, height: h)
    }
}

private extension CGSize {
    func insetBy(dx: CGFloat, dy: CGFloat) -> CGSize {
        CGSize(width: max(1, width - dx * 2), height: max(1, height - dy * 2))
    }
}
