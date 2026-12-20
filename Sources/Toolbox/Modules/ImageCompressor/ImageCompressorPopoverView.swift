import AppKit
import SwiftUI

@MainActor
private final class ImageCompressorPopoverLocalState: ObservableObject {
    @Published var customMaxSideText: String = "1600"
    @Published var customPercentText: String = "50"
    @Published var customExactWidthText: String = "1280"
    @Published var customExactHeightText: String = "720"
    @Published var customTargetKBText: String = "500"
}

@MainActor
private final class StudioInfoPopoverState: ObservableObject {
    @Published var isPresented: Bool = false
}

private struct StudioInfoButton: View {
    let title: String
    let message: String
    @StateObject private var state = StudioInfoPopoverState()

    var body: some View {
        Button {
            state.isPresented.toggle()
        } label: {
            Image(systemName: "info.circle")
                .toolboxFont(.caption2)
                .foregroundStyle(.secondary)
                .padding(2)
        }
        .buttonStyle(.plain)
        .help(message)
        .pointerCursor()
        .popover(isPresented: $state.isPresented, arrowEdge: .trailing) {
            VStack(alignment: .leading, spacing: 6) {
                Text(title)
                    .toolboxFont(.caption.weight(.semibold))
                    .foregroundStyle(.primary)
                Text(message)
                    .toolboxFont(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(12)
            .frame(width: 248, alignment: .leading)
            .toolboxDarkAppearance()
        }
    }
}

struct ImageCompressorPopoverView: View {
    @ObservedObject var module: ImageCompressorModule
    @ObservedObject var uiState: ImageCompressorPopoverUIState
    @ObservedObject var batchRunner: ImageCompressorBatchRunner
    @ObservedObject private var configManager = ConfigManager.shared
    let onClose: () -> Void

    @StateObject private var localState = ImageCompressorPopoverLocalState()

    private let maxDimensionPresets = [2048, 1600, 1280, 800]
    private let percentPresets = [75, 50, 25]
    private let targetSizePresetsKB = [100, 200, 500, 1024, 2048]

    var body: some View {
        Group {
            if let cropID = uiState.activeCropItemID,
               let cropItem = batchRunner.item(withID: cropID) {
                ImageCompressorCropView(
                    module: module,
                    uiState: uiState,
                    batchRunner: batchRunner,
                    item: cropItem,
                    onBack: {
                        uiState.activeCropItemID = nil
                    }
                )
            } else {
                batchModeView
            }
        }
        .frame(minWidth: 700, minHeight: 480)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay {
            if uiState.isDragTargeted {
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(Color.teal, style: StrokeStyle(lineWidth: 2.5, dash: [7, 5]))
                    .background(Color.teal.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                    .padding(6)
                    .allowsHitTesting(false)
            }
        }
        .onAppear {
            syncLocalInputsFromUIState()
        }
        .onChange(of: uiState.openSequence) { _, _ in
            syncLocalInputsFromUIState()
        }
        .toolboxDarkAppearance()
    }

    // MARK: - Main Two-Pane Studio View

    private var batchModeView: some View {
        VStack(spacing: 0) {
            headerBar
            Divider().opacity(0.5)

            HStack(spacing: 0) {
                leftBatchPane
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                Divider().opacity(0.5)

                rightInspectorPane
                    .frame(width: 304)
                    .frame(maxHeight: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider().opacity(0.5)
            footerActionBar
        }
    }

    private var headerBar: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 8)
                    .fill(
                        LinearGradient(
                            colors: [Color.teal.opacity(0.28), Color.cyan.opacity(0.14)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 28, height: 28)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .strokeBorder(Color.teal.opacity(0.35), lineWidth: 0.75)
                    )
                Image(systemName: "photo.badge.arrow.down")
                    .toolboxFont(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.teal)
            }

            VStack(alignment: .leading, spacing: 1) {
                Text("Image Studio")
                    .toolboxFont(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                Text(headerSubtitle)
                    .toolboxFont(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            if !batchRunner.items.isEmpty {
                Button {
                    _ = module.pasteFromClipboard()
                } label: {
                    Label("Paste", systemImage: "doc.on.clipboard")
                        .toolboxFont(.caption2.weight(.semibold))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Paste image from clipboard (⌘V)")
                .pointerCursor()

                Button {
                    module.chooseFilesWithOpenPanel()
                } label: {
                    Label("Add…", systemImage: "plus")
                        .toolboxFont(.caption2.weight(.semibold))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Choose files or folders")
                .pointerCursor()

                Button {
                    batchRunner.clearSession()
                } label: {
                    Image(systemName: "trash")
                        .toolboxFont(.caption)
                        .foregroundStyle(.secondary)
                        .padding(5)
                        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
                .help("Clear the batch and preview cache — the studio starts clean on next open")
                .pointerCursor()
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private var headerSubtitle: String {
        guard !batchRunner.items.isEmpty else {
            return "100% offline · Compress, resize, convert & crop"
        }
        let before = ImageCompressorModule.formatBytes(batchRunner.totalBeforeBytes)
        let after = ImageCompressorModule.formatBytes(batchRunner.totalEstimatedAfterBytes)
        let savedPct = Int(batchRunner.totalSavedPercent.rounded())
        if savedPct > 0 {
            return "\(batchRunner.items.count) item(s) · \(before) → ≈ \(after) (-\(savedPct)%)"
        }
        return "\(batchRunner.items.count) item(s) · \(before)"
    }

    // MARK: - Left Batch Pane

    @ViewBuilder
    private var leftBatchPane: some View {
        if batchRunner.items.isEmpty {
            emptyDropZone
        } else {
            itemListArea
        }
    }

    private var emptyDropZone: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(Color.teal.opacity(0.14))
                    .frame(width: 60, height: 60)
                Image(systemName: "photo.stack")
                    .toolboxFont(.system(size: 25, weight: .medium))
                    .foregroundStyle(.teal)
            }

            VStack(spacing: 4) {
                Text("Drop images or a folder here")
                    .toolboxFont(.headline)
                    .foregroundStyle(.primary)
                Text("Supports PNG, JPEG, HEIC, WebP, TIFF, GIF & BMP\n100% private and offline on your Mac")
                    .toolboxFont(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(2)
            }

            HStack(spacing: 10) {
                Button {
                    module.chooseFilesWithOpenPanel()
                } label: {
                    Label("Choose Files…", systemImage: "folder")
                }
                .buttonStyle(.toolboxProminent(.teal))
                .controlSize(.regular)
                .help("Choose files or folders to add to the batch")
                .pointerCursor()

                Button {
                    _ = module.pasteFromClipboard()
                } label: {
                    Label("Paste (⌘V)", systemImage: "doc.on.clipboard")
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)
                .help("Paste an image from the clipboard")
                .pointerCursor()
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(
                    uiState.isDragTargeted ? Color.teal : Color.primary.opacity(0.14),
                    style: StrokeStyle(lineWidth: 1.5, dash: [6, 4])
                )
                .background(Color.primary.opacity(0.025), in: RoundedRectangle(cornerRadius: 10))
                .padding(14)
        )
    }

    private var itemListArea: some View {
        ScrollView {
            LazyVStack(spacing: 7) {
                if let note = batchRunner.folderTruncationNote ?? batchRunner.statusMessage {
                    HStack(spacing: 6) {
                        Image(systemName: "info.circle.fill")
                            .foregroundStyle(.teal)
                        Text(note)
                            .toolboxFont(.caption2)
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.teal.opacity(0.10), in: RoundedRectangle(cornerRadius: 7))
                }

                ForEach(batchRunner.items) { item in
                    batchRow(for: item)
                }

                if batchRunner.items.count <= 4 {
                    HStack(spacing: 6) {
                        Image(systemName: "plus.square.dashed")
                            .toolboxFont(.caption2)
                            .foregroundStyle(.secondary)
                        Text("Drop more images or press ⌘V to add to batch")
                            .toolboxFont(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(
                        RoundedRectangle(cornerRadius: 8)
                            .strokeBorder(Color.primary.opacity(0.10), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    )
                    .padding(.top, 2)
                }
            }
            .padding(12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func batchRow(for item: ImageBatchItem) -> some View {
        HStack(spacing: 10) {
            Group {
                if let thumb = item.thumbnail {
                    Image(nsImage: thumb)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                } else {
                    ZStack {
                        Color.primary.opacity(0.06)
                        Image(systemName: "photo")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .frame(width: 48, height: 48)
            .clipShape(RoundedRectangle(cornerRadius: 7))
            .overlay(
                RoundedRectangle(cornerRadius: 7)
                    .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.75)
            )

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(item.displayName)
                        .toolboxFont(.callout.weight(.medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    if let result = item.result {
                        let srcLabel = ImageProcessingEngine.displayLabel(forUTI: result.detectedSourceUTI)
                        let dstLabel = ImageProcessingEngine.displayLabel(forUTI: result.outputUTI)
                        if srcLabel != dstLabel {
                            StatusBadge(text: "\(srcLabel) → \(dstLabel)", color: .cyan)
                        }
                    }

                    if !item.transform.isIdentity {
                        StatusBadge(text: "Cropped", color: .teal)
                    }
                }

                rowSubtitleAndSize(for: item)

                if let result = item.result, !result.badges.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 4) {
                            ForEach(Array(result.badges.prefix(4).enumerated()), id: \.offset) { _, badge in
                                Text(badge.label)
                                    .toolboxFont(.system(size: 9.5, weight: .semibold))
                                    .foregroundStyle(badge.isWarning ? .toolboxWarning : .teal)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1.5)
                                    .background(
                                        (badge.isWarning ? Color.toolboxWarning : Color.teal).opacity(0.14),
                                        in: Capsule()
                                    )
                                    .help(badge.tooltip)
                            }
                        }
                    }
                }
            }

            Spacer(minLength: 4)

            if let result = item.result {
                let pct = Int(result.savedPercent.rounded())
                if pct > 0 {
                    Text("-\(pct)%")
                        .toolboxFont(.caption2.monospacedDigit().weight(.bold))
                        .foregroundStyle(.green)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(Color.green.opacity(0.14), in: Capsule())
                }
            }

            HStack(spacing: 4) {
                Button {
                    uiState.activeCropItemID = item.id
                } label: {
                    Image(systemName: "crop.rotate")
                        .toolboxFont(.caption.weight(.semibold))
                        .padding(5)
                        .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
                .help("Crop & Rotate")
                .pointerCursor()

                Button {
                    _ = module.copyItemToClipboard(id: item.id)
                } label: {
                    Image(systemName: "doc.on.clipboard")
                        .toolboxFont(.caption.weight(.semibold))
                        .padding(5)
                        .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
                .help("Copy processed image")
                .pointerCursor()

                Button {
                    batchRunner.removeItem(id: item.id)
                } label: {
                    Image(systemName: "xmark")
                        .toolboxFont(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(5)
                }
                .buttonStyle(.plain)
                .help("Remove from batch")
                .pointerCursor()
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 9))
        .overlay(
            RoundedRectangle(cornerRadius: 9)
                .strokeBorder(
                    item.state.isTerminalError ? Color.toolboxWarning.opacity(0.45) : Color.primary.opacity(0.09),
                    lineWidth: 0.75
                )
        )
    }

    @ViewBuilder
    private func rowSubtitleAndSize(for item: ImageBatchItem) -> some View {
        let beforeStr = ImageCompressorModule.formatBytes(item.originalByteCount)
        let origDims = item.pixelSize.width > 0 ? "\(Int(item.pixelSize.width))×\(Int(item.pixelSize.height))" : nil
        switch item.state {
        case .queued:
            let dimsText = origDims.map { " · \($0)" } ?? ""
            Text("\(beforeStr)\(dimsText)\(item.isStale ? " · updating" : "")")
                .toolboxFont(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
        case .processing:
            HStack(spacing: 4) {
                ProgressView().controlSize(.mini)
                Text("Processing \(beforeStr)…")
                    .toolboxFont(.caption2)
                    .foregroundStyle(.teal)
            }
        case .previewed(let isApprox):
            if let result = item.result {
                let afterStr = ImageCompressorModule.formatBytes(result.outputByteCount)
                let prefix = (isApprox || item.isStale) ? "≈ " : ""
                let dimsSuffix = formattedDimensionDelta(result: result)
                Text("\(beforeStr) → \(prefix)\(afterStr)\(dimsSuffix)")
                    .toolboxFont(.caption2.monospacedDigit())
                    .foregroundStyle(item.isStale ? Color.secondary : Color.primary)
                    .lineLimit(1)
            } else {
                Text(beforeStr)
                    .toolboxFont(.caption2)
                    .foregroundStyle(.secondary)
            }
        case .applied(let summary):
            if let result = item.result {
                let afterStr = ImageCompressorModule.formatBytes(result.outputByteCount)
                let dimsSuffix = formattedDimensionDelta(result: result)
                Text("\(beforeStr) → \(afterStr)\(dimsSuffix) · \(summary)")
                    .toolboxFont(.caption2.monospacedDigit())
                    .foregroundStyle(.teal)
                    .lineLimit(1)
            } else {
                Text(summary)
                    .toolboxFont(.caption2)
                    .foregroundStyle(.teal)
            }
        case .error(let msg):
            Text(msg)
                .toolboxFont(.caption2)
                .foregroundStyle(.toolboxWarning)
                .lineLimit(2)
        case .cancelled:
            Text("\(beforeStr) · Cancelled")
                .toolboxFont(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    private func formattedDimensionDelta(result: ImageProcessingResult) -> String {
        let sw = Int(result.sourcePixelSize.width)
        let sh = Int(result.sourcePixelSize.height)
        let ow = Int(result.outputPixelSize.width)
        let oh = Int(result.outputPixelSize.height)
        guard sw > 0, ow > 0 else { return "" }
        if sw != ow || sh != oh {
            return " · \(sw)×\(sh) → \(ow)×\(oh)"
        }
        return " · \(ow)×\(oh)"
    }

    // MARK: - Right Settings Inspector Pane

    private var allStagedItemsAreLosslessKeepOriginal: Bool {
        guard uiState.outputFormat == .keepOriginal, !batchRunner.items.isEmpty else {
            return false
        }
        return batchRunner.items.allSatisfy { item in
            if let result = item.result {
                return !ImageProcessingEngine.isLossyUTI(result.outputUTI)
            }
            let ext = item.sourceExtension?.lowercased() ?? ""
            return ["png", "tiff", "tif", "bmp", "gif"].contains(ext)
        }
    }

    private var rightInspectorPane: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                inspectorCompressToSection
                Divider().opacity(0.4)
                inspectorFormatSection
                Divider().opacity(0.4)
                inspectorQualitySection
                Divider().opacity(0.4)
                inspectorResizeSection
                Divider().opacity(0.4)
                inspectorPrivacySection
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
        }
        .background(Color.primary.opacity(0.025))
        .onChange(of: uiState.outputFormat) { _, _ in triggerPreviewRefresh() }
        .onChange(of: uiState.quality) { _, _ in triggerPreviewRefresh() }
        .onChange(of: uiState.sizingMode) { _, _ in triggerPreviewRefresh() }
        .onChange(of: uiState.maxDimensionPixels) { _, _ in triggerPreviewRefresh() }
        .onChange(of: uiState.resizePercent) { _, _ in triggerPreviewRefresh() }
        .onChange(of: uiState.exactWidthPixels) { _, _ in triggerPreviewRefresh() }
        .onChange(of: uiState.exactHeightPixels) { _, _ in triggerPreviewRefresh() }
        .onChange(of: uiState.exactMaintainAspect) { _, _ in triggerPreviewRefresh() }
        .onChange(of: uiState.allowUpscale) { _, _ in triggerPreviewRefresh() }
        .onChange(of: uiState.targetSizeBytes) { _, _ in triggerPreviewRefresh() }
        .onChange(of: uiState.stripMetadata) { _, _ in triggerPreviewRefresh() }
        .onChange(of: uiState.keepIPTCCopyright) { _, _ in triggerPreviewRefresh() }
        .onChange(of: uiState.jpegAlphaBackground) { _, _ in triggerPreviewRefresh() }
    }

    // 0. Compress To (target-size presets)

    private enum CompressPreset: String, CaseIterable {
        case light = "Light"
        case hard = "Hard"
        case aggressive = "Aggressive"

        var targetBytes: Int {
            switch self {
            case .light: return 2 * 1024 * 1024
            case .hard: return 500 * 1024
            case .aggressive: return 100 * 1024
            }
        }

        var detail: String {
            switch self {
            case .light: return "≤ 2 MB"
            case .hard: return "≤ 500 KB"
            case .aggressive: return "≤ 100 KB"
            }
        }

        var helpText: String {
            switch self {
            case .light:
                return "Light — gentle target (≤ 2 MB). Minimal quality loss; best for keeping sharp detail."
            case .hard:
                return "Hard — moderate target (≤ 500 KB). Noticeable quality loss; still crisp enough for most uploads."
            case .aggressive:
                return "Aggressive — tight target (≤ 100 KB). Quality may drop drastically; consider Max Side instead."
            }
        }
    }

    private var selectedCompressPreset: CompressPreset? {
        guard uiState.sizingMode == .targetSize else { return nil }
        return CompressPreset.allCases.first { $0.targetBytes == uiState.targetSizeBytes }
    }

    private var isLosslessOutput: Bool {
        if uiState.outputFormat == .png { return true }
        if uiState.outputFormat == .keepOriginal {
            return allStagedItemsAreLosslessKeepOriginal
        }
        return false
    }

    private var compressionWarning: (text: String, severe: Bool)? {
        guard uiState.sizingMode == .targetSize else { return nil }
        let ratios = batchRunner.items.compactMap { item -> Double? in
            guard item.originalByteCount > 0 else { return nil }
            return Double(uiState.targetSizeBytes) / Double(item.originalByteCount)
        }
        let avgRatio = ratios.isEmpty ? nil : ratios.reduce(0, +) / Double(ratios.count)
        let severe = selectedCompressPreset == .aggressive || (avgRatio ?? 1) < 0.2
        let ratioNote = avgRatio.flatMap { $0 < 1 ? " That's ~\(Int(($0 * 100).rounded()))% of a typical staged image." : nil } ?? ""
        if isLosslessOutput {
            if severe {
                return ("Lossless format: the target can't be met by quality — the image will be heavily downscaled to fit.\(ratioNote)", true)
            }
            if uiState.targetSizeBytes <= 500 * 1024 {
                return ("Lossless format: a small target means fewer pixels, not lower quality.\(ratioNote)", false)
            }
            return nil
        }
        if severe {
            return ("Quality may drop drastically — this target forces heavy re-encoding and likely downscaling.\(ratioNote) Consider Max Side instead.", true)
        }
        if uiState.targetSizeBytes <= 500 * 1024 {
            return ("Small target: expect noticeable quality loss — quality is auto-tuned down to fit.\(ratioNote)", false)
        }
        return nil
    }

    private var inspectorCompressToSection: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                inspectorSectionHeader("COMPRESS TO")
                StudioInfoButton(
                    title: "Compress-To Presets",
                    message: "Light / Hard / Aggressive pick a target file size and auto-tune quality — and dimensions if needed — to fit it. Small targets sacrifice quality, so warnings appear when the drop could be drastic."
                )
                Spacer()
            }

            HStack(spacing: 5) {
                ForEach(CompressPreset.allCases, id: \.self) { preset in
                    compressPresetButton(preset)
                }
            }

            if let warning = compressionWarning {
                let tint = warning.severe ? Color.red : Color.toolboxWarning
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .toolboxFont(.caption2.weight(.semibold))
                        .foregroundStyle(tint)
                        .padding(.top, 1)
                    Text(warning.text)
                        .toolboxFont(.caption2)
                        .foregroundStyle(tint)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(tint.opacity(0.11), in: RoundedRectangle(cornerRadius: 7))
                .overlay(
                    RoundedRectangle(cornerRadius: 7)
                        .strokeBorder(tint.opacity(0.35), lineWidth: 0.75)
                )
            }
        }
    }

    private func compressPresetButton(_ preset: CompressPreset) -> some View {
        let active = selectedCompressPreset == preset
        return Button {
            uiState.sizingMode = .targetSize
            uiState.targetSizeBytes = preset.targetBytes
            localState.customTargetKBText = "\(preset.targetBytes / 1024)"
        } label: {
            VStack(spacing: 1) {
                Text(preset.rawValue)
                    .toolboxFont(.caption2.weight(.semibold))
                Text(preset.detail)
                    .toolboxFont(.system(size: 9.5))
                    .foregroundStyle(active ? .teal : .secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 6)
            .padding(.vertical, 5)
            .background(
                active ? Color.teal.opacity(0.22) : Color.primary.opacity(0.06),
                in: RoundedRectangle(cornerRadius: 6)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(
                        active ? Color.teal.opacity(0.45) : Color.primary.opacity(0.08),
                        lineWidth: 0.75
                    )
            )
            .foregroundStyle(active ? .teal : .secondary)
        }
        .buttonStyle(.plain)
        .help(preset.helpText)
        .pointerCursor()
    }

    // 1. Output Format

    private var inspectorFormatSection: some View {
        let availableFormats = module.engine.writabilityProbe.availableOutputFormats
        let topRowFormats = availableFormats.filter { $0 == .keepOriginal || $0 == .jpeg || $0 == .png }
        let bottomRowFormats = availableFormats.filter { $0 == .heic || $0 == .avif }

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 4) {
                inspectorSectionHeader("OUTPUT FORMAT")
                StudioInfoButton(
                    title: "Image Format Guide",
                    message: "• JPEG (Joint Photographic Experts Group): Universal small photo format, no transparency.\n• PNG (Portable Network Graphics): Lossless quality & transparency, best for UI screenshots.\n• HEIC (High Efficiency Image Container): Apple's compact format (~40% smaller than JPEG) with transparency.\n• AVIF (AV1 Image File Format): Next-gen royalty-free format (~50% smaller than JPEG) with transparency; some older apps may not open it yet."
                )
                Spacer()
            }

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 5) {
                    ForEach(topRowFormats, id: \.self) { fmt in
                        formatPill(fmt)
                    }
                }
                if !bottomRowFormats.isEmpty {
                    HStack(spacing: 5) {
                        ForEach(bottomRowFormats, id: \.self) { fmt in
                            formatPill(fmt)
                        }
                    }
                }
            }

            Text(selectedFormatHelperText)
                .toolboxFont(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func formatPill(_ fmt: ImageOutputFormat) -> some View {
        let helpText = switch fmt {
        case .keepOriginal: "Keep the source format (converts read-only WebP)"
        case .jpeg: "Small photo files with wide compatibility (no transparency)"
        case .png: "Lossless sharpness & transparency"
        case .heic: "Compact Apple format (~40% smaller than JPEG) with alpha"
        case .avif: "Next-gen compact web format with transparency"
        }
        return pillButton(
            fmt.label,
            isSelected: uiState.outputFormat == fmt,
            expand: true
        ) {
            uiState.outputFormat = fmt
        }
        .help(helpText)
    }

    private var selectedFormatHelperText: String {
        switch uiState.outputFormat {
        case .keepOriginal:
            return "Keeps original format; converts read-only WebP cleanly."
        case .jpeg:
            return "Small photo files with wide compatibility (no transparency)."
        case .png:
            return "Lossless sharpness & transparency; best for screenshots."
        case .heic:
            return "Apple compact format (~40% smaller than JPEG) with alpha."
        case .avif:
            return "Next-gen compact web format with transparency support."
        }
    }

    // 2. Quality

    private var inspectorQualitySection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                inspectorSectionHeader("QUALITY")
                StudioInfoButton(
                    title: "Compression Quality",
                    message: "JPEG, HEIC & AVIF quality — higher keeps more detail but larger files. PNG is lossless and ignores this slider. In Target Size mode, quality is auto-tuned to fit the target."
                )
                Spacer()
                if uiState.sizingMode != .targetSize
                    && uiState.outputFormat != .png
                    && !allStagedItemsAreLosslessKeepOriginal {
                    Text("\(Int((uiState.quality * 100).rounded()))%")
                        .toolboxFont(.caption.monospacedDigit().weight(.semibold))
                        .foregroundStyle(.teal)
                }
            }

            if uiState.sizingMode == .targetSize {
                let kb = uiState.targetSizeBytes / 1024
                let targetText = kb >= 1024 && kb % 1024 == 0 ? "\(kb / 1024) MB" : "\(kb) KB"
                Text("Auto-tuned to fit under \(targetText).")
                    .toolboxFont(.caption2.weight(.medium))
                    .foregroundStyle(.teal)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.teal.opacity(0.11), in: RoundedRectangle(cornerRadius: 7))
            } else if uiState.outputFormat == .png || allStagedItemsAreLosslessKeepOriginal {
                VStack(alignment: .leading, spacing: 6) {
                    Text("PNG is lossless — switch format or resize below to shrink further.")
                        .toolboxFont(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: 6) {
                        Text("Shrink via:")
                            .toolboxFont(.caption2)
                            .foregroundStyle(.secondary)
                        pillButton("JPEG", isSelected: false) {
                            uiState.outputFormat = .jpeg
                        }
                        pillButton("HEIC", isSelected: false) {
                            uiState.outputFormat = .heic
                        }
                        if module.engine.writabilityProbe.supportsAVIF {
                            pillButton("AVIF", isSelected: false) {
                                uiState.outputFormat = .avif
                            }
                        }
                    }
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 7))
            } else {
                Slider(value: $uiState.quality, in: 0.10...1.0, step: 0.01)
                    .tint(.teal)
                    .help("Encode quality: 50% is drastic but small; 95% is near-lossless.")
                    .pointerCursor()

                HStack(spacing: 5) {
                    qualityPresetButton("Small", detail: "50%", value: 0.50)
                    qualityPresetButton("Balanced", detail: "78%", value: 0.78)
                    qualityPresetButton("High", detail: "95%", value: 0.95)
                }
            }
        }
    }

    // 3. Resize

    private var inspectorResizeSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                inspectorSectionHeader("RESIZE")
                StudioInfoButton(
                    title: "Resize Modes",
                    message: "Original keeps dimensions · Max Side caps the longest edge · Scale % shrinks proportionally · Exact W×H fits within (or stretches to) exact pixels · Target Size auto-fits under a file size."
                )
                Spacer()
            }

            Picker("", selection: $uiState.sizingMode) {
                ForEach(ImageSizingMode.allCases, id: \.self) { mode in
                    Text(mode.label).tag(mode)
                }
            }
            .labelsHidden()
            .frame(maxWidth: .infinity)
            .help("How the image is resized before export.")
            .pointerCursor()

            sizingPresetControls
        }
    }

    @ViewBuilder
    private var sizingPresetControls: some View {
        switch uiState.sizingMode {
        case .noCap:
            Text("Keeps original pixel dimensions. Use Crop on a row for manual trim.")
                .toolboxFont(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

        case .maxDimension:
            VStack(alignment: .leading, spacing: 6) {
                LazyVGrid(
                    columns: [GridItem(.flexible(), spacing: 5), GridItem(.flexible(), spacing: 5)],
                    spacing: 5
                ) {
                    ForEach(maxDimensionPresets, id: \.self) { px in
                        pillButton("≤ \(px) px", isSelected: uiState.maxDimensionPixels == px, expand: true) {
                            uiState.maxDimensionPixels = px
                            localState.customMaxSideText = "\(px)"
                        }
                        .help("Cap the longest side at \(px) px")
                    }
                }

                HStack(spacing: 6) {
                    Text("Custom")
                        .toolboxFont(.caption2)
                        .foregroundStyle(.secondary)
                    TextField("px", text: $localState.customMaxSideText)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 72)
                        .toolboxFont(.caption2.monospacedDigit())
                        .onSubmit { commitCustomMaxSide() }
                    Text("px max side")
                        .toolboxFont(.caption2)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Set") { commitCustomMaxSide() }
                        .help("Apply this custom value")
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .pointerCursor()
                }
            }

        case .percentage:
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 5) {
                    ForEach(percentPresets, id: \.self) { pct in
                        pillButton("\(pct)%", isSelected: uiState.resizePercent == pct, expand: true) {
                            uiState.resizePercent = pct
                            localState.customPercentText = "\(pct)"
                        }
                        .help("Scale both dimensions to \(pct)%")
                    }
                }

                HStack(spacing: 6) {
                    Text("Custom")
                        .toolboxFont(.caption2)
                        .foregroundStyle(.secondary)
                    TextField("%", text: $localState.customPercentText)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 64)
                        .toolboxFont(.caption2.monospacedDigit())
                        .onSubmit { commitCustomPercent() }
                    Text("% scale")
                        .toolboxFont(.caption2)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Set") { commitCustomPercent() }
                        .help("Apply this custom value")
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .pointerCursor()
                }
            }

        case .exactDimensions:
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 5) {
                    TextField("W", text: $localState.customExactWidthText)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: .infinity)
                        .toolboxFont(.caption2.monospacedDigit())
                        .onSubmit { commitExactDimensions() }
                    Text("×")
                        .toolboxFont(.caption2)
                        .foregroundStyle(.secondary)
                    TextField("H", text: $localState.customExactHeightText)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: .infinity)
                        .toolboxFont(.caption2.monospacedDigit())
                        .onSubmit { commitExactDimensions() }
                    Button("Set") { commitExactDimensions() }
                        .help("Apply this custom value")
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .pointerCursor()
                }

                VStack(alignment: .leading, spacing: 4) {
                    Toggle("Lock aspect ratio (fit inside W×H)", isOn: $uiState.exactMaintainAspect)
                        .toggleStyle(.checkbox)
                        .toolboxFont(.caption2)
                        .pointerCursor()

                    Toggle("Allow enlarging smaller images", isOn: $uiState.allowUpscale)
                        .toggleStyle(.checkbox)
                        .toolboxFont(.caption2)
                        .pointerCursor()
                }
            }

        case .targetSize:
            VStack(alignment: .leading, spacing: 6) {
                LazyVGrid(
                    columns: [
                        GridItem(.flexible(), spacing: 5),
                        GridItem(.flexible(), spacing: 5),
                        GridItem(.flexible(), spacing: 5)
                    ],
                    spacing: 5
                ) {
                    ForEach(targetSizePresetsKB, id: \.self) { kb in
                        let label = kb >= 1024 ? "\(kb / 1024) MB" : "\(kb) KB"
                        pillButton("≤ \(label)", isSelected: uiState.targetSizeBytes == kb * 1024, expand: true) {
                            uiState.targetSizeBytes = kb * 1024
                            localState.customTargetKBText = "\(kb)"
                        }
                        .help("Auto-fit under \(label)")
                    }
                }

                HStack(spacing: 6) {
                    Text("Custom")
                        .toolboxFont(.caption2)
                        .foregroundStyle(.secondary)
                    TextField("KB", text: $localState.customTargetKBText)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 72)
                        .toolboxFont(.caption2.monospacedDigit())
                        .onSubmit { commitCustomTargetKB() }
                    Text("KB max")
                        .toolboxFont(.caption2)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Set") { commitCustomTargetKB() }
                        .help("Apply this custom value")
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .pointerCursor()
                }

                Text("For quick sizes, use the Light / Hard / Aggressive presets at the top of this panel.")
                    .toolboxFont(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // 4. Privacy & Options

    private var showsJPEGBackgroundControl: Bool {
        uiState.outputFormat == .jpeg || uiState.outputFormat == .keepOriginal
    }

    private var inspectorPrivacySection: some View {
        VStack(alignment: .leading, spacing: 7) {
            inspectorSectionHeader("PRIVACY & OPTIONS")

            HStack(spacing: 6) {
                Toggle("Remove Metadata (EXIF & GPS)", isOn: $uiState.stripMetadata)
                    .toggleStyle(.checkbox)
                    .toolboxFont(.caption)
                    .pointerCursor()
                StudioInfoButton(
                    title: "EXIF & GPS Metadata",
                    message: "EXIF stores camera model, lens, exposure settings, and timestamps. GPS stores the exact latitude and longitude where a photo was taken. Recommended on when sharing publicly."
                )
                Spacer()
            }

            if uiState.stripMetadata {
                HStack(spacing: 6) {
                    Toggle("Keep Copyright (IPTC)", isOn: $uiState.keepIPTCCopyright)
                        .toggleStyle(.checkbox)
                        .toolboxFont(.caption2)
                        .pointerCursor()
                    StudioInfoButton(
                        title: "IPTC Copyright & Title",
                        message: "IPTC tags store title, description, photographer credit, and copyright notice. Enabling this preserves authorship credit while still stripping camera details and GPS coordinates."
                    )
                    Spacer()
                }
                .padding(.leading, 18)
            }

            if showsJPEGBackgroundControl {
                HStack(spacing: 6) {
                    Text("Transparent Fill")
                        .toolboxFont(.caption)
                        .foregroundStyle(.primary)
                    StudioInfoButton(
                        title: "JPEG Transparent Background Fill",
                        message: "JPEG images cannot store transparency. When converting transparent PNG or WebP images to JPEG, transparent areas are filled with White or Black."
                    )
                    Spacer()
                    Picker("", selection: $uiState.jpegAlphaBackground) {
                        ForEach(ImageOpaqueBackground.allCases, id: \.self) { bg in
                            Text(bg.label).tag(bg)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 96)
                    .pointerCursor()
                }
                .padding(.top, 2)
            }
        }
    }

    private func inspectorSectionHeader(_ title: String) -> some View {
        Text(title)
            .toolboxFont(.system(size: 10.5, weight: .semibold))
            .tracking(0.6)
            .foregroundStyle(.secondary)
    }

    private func pillButton(
        _ title: String,
        isSelected: Bool,
        expand: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .toolboxFont(.caption2.weight(.semibold))
                .lineLimit(1)
                .frame(maxWidth: expand ? .infinity : nil)
                .padding(.horizontal, 8)
                .padding(.vertical, 4.5)
                .background(
                    isSelected ? Color.teal.opacity(0.24) : Color.primary.opacity(0.06),
                    in: RoundedRectangle(cornerRadius: 6)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .strokeBorder(
                            isSelected ? Color.teal.opacity(0.5) : Color.primary.opacity(0.08),
                            lineWidth: 0.75
                        )
                )
                .foregroundStyle(isSelected ? .teal : .primary)
        }
        .buttonStyle(.plain)
        .pointerCursor()
    }

    private func qualityPresetButton(_ title: String, detail: String, value: Double) -> some View {
        let active = abs(uiState.quality - value) < 0.015
        return Button {
            uiState.quality = value
        } label: {
            Text(title)
                .toolboxFont(.caption2.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
                .background(
                    active ? Color.teal.opacity(0.22) : Color.primary.opacity(0.06),
                    in: RoundedRectangle(cornerRadius: 5)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 5)
                        .strokeBorder(
                            active ? Color.teal.opacity(0.45) : Color.primary.opacity(0.08),
                            lineWidth: 0.75
                        )
                )
                .foregroundStyle(active ? Color.teal : Color.secondary)
        }
        .buttonStyle(.plain)
        .help("\(title) quality (\(detail))")
        .pointerCursor()
    }

    // MARK: - Footer Output Bar

    private var footerActionBar: some View {
        HStack(spacing: 10) {
            Text("Save to")
                .toolboxFont(.caption.weight(.medium))
                .foregroundStyle(.secondary)

            Picker("", selection: $uiState.saveBehavior) {
                ForEach(ImageSaveBehavior.allCases, id: \.self) { behavior in
                    Text(behavior.label).tag(behavior)
                }
            }
            .labelsHidden()
            .frame(width: 210)
            .help("Where processed images land: alongside the original, clipboard, a folder, or overwrite (with Trash backup).")
            .pointerCursor()

            if !batchRunner.items.isEmpty {
                let savedPct = Int(batchRunner.totalSavedPercent.rounded())
                let afterText = ImageCompressorModule.formatBytes(batchRunner.totalEstimatedAfterBytes)
                Text(savedPct > 0 ? "≈ \(afterText) (-\(savedPct)%)" : "≈ \(afterText)")
                    .toolboxFont(.caption.monospacedDigit().weight(.medium))
                    .foregroundStyle(savedPct > 0 ? .teal : .secondary)
                    .lineLimit(1)
            }

            Spacer()

            if batchRunner.isRunning {
                Button("Cancel") {
                    batchRunner.cancelCurrentRun()
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)
                .help("Cancel the current run — already-processed images are kept.")
                .pointerCursor()
            } else {
                Button {
                    module.applyBatchWithCurrentOptions()
                } label: {
                    Label(applyButtonTitle, systemImage: "checkmark.circle.fill")
                }
                .buttonStyle(.toolboxProminent(.teal))
                .controlSize(.regular)
                .help("Process the staged images now, using the save behavior chosen below.")
                .disabled(batchRunner.items.isEmpty)
                .pointerCursor(!batchRunner.items.isEmpty)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private var applyButtonTitle: String {
        switch uiState.saveBehavior {
        case .copyToClipboard: return "Apply & Copy"
        case .saveAlongsideWithSuffix: return "Export"
        case .saveToFolder: return "Save to Folder…"
        case .overwriteOriginals: return "Overwrite"
        }
    }

    // MARK: - Custom Value Commits & Preview Refresh

    private func syncLocalInputsFromUIState() {
        localState.customMaxSideText = "\(uiState.maxDimensionPixels)"
        localState.customPercentText = "\(uiState.resizePercent)"
        localState.customExactWidthText = "\(uiState.exactWidthPixels)"
        localState.customExactHeightText = "\(uiState.exactHeightPixels)"
        localState.customTargetKBText = "\(max(10, uiState.targetSizeBytes / 1024))"
    }

    private func commitCustomMaxSide() {
        if let px = Int(localState.customMaxSideText.trimmingCharacters(in: .whitespacesAndNewlines)) {
            let clamped = ImageCompressorConfig.clampedMaxDimension(px)
            uiState.maxDimensionPixels = clamped
            localState.customMaxSideText = "\(clamped)"
        }
    }

    private func commitCustomPercent() {
        if let pct = Int(localState.customPercentText.trimmingCharacters(in: .whitespacesAndNewlines)) {
            let clamped = ImageCompressorConfig.clampedResizePercent(pct)
            uiState.resizePercent = clamped
            localState.customPercentText = "\(clamped)"
        }
    }

    private func commitExactDimensions() {
        let rawW = Int(localState.customExactWidthText.trimmingCharacters(in: .whitespacesAndNewlines)) ?? uiState.exactWidthPixels
        let rawH = Int(localState.customExactHeightText.trimmingCharacters(in: .whitespacesAndNewlines)) ?? uiState.exactHeightPixels
        let cw = ImageCompressorConfig.clampedExactDimension(rawW)
        let ch = ImageCompressorConfig.clampedExactDimension(rawH)
        uiState.exactWidthPixels = cw
        uiState.exactHeightPixels = ch
        localState.customExactWidthText = "\(cw)"
        localState.customExactHeightText = "\(ch)"
    }

    private func commitCustomTargetKB() {
        if let kb = Int(localState.customTargetKBText.trimmingCharacters(in: .whitespacesAndNewlines)), kb >= 10 {
            let clampedBytes = ImageCompressorConfig.clampedTargetSizeBytes(kb * 1024)
            uiState.targetSizeBytes = clampedBytes
            localState.customTargetKBText = "\(clampedBytes / 1024)"
        }
    }

    private func triggerPreviewRefresh() {
        batchRunner.scheduleLargestItemPreview(options: uiState.currentOptions())
    }
}
