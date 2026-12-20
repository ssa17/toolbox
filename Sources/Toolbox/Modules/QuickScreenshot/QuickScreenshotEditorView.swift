import AppKit
import SwiftUI

// MARK: - SwiftUI Editor View

@MainActor
final class QuickScreenshotEditorUIState: ObservableObject {
    enum ActiveDragMode {
        case none
        case placeTap
        case drawNew
        case moveSelected(initialItem: AnnotationItem)
        case resizeRectHandle(initialItem: AnnotationItem, corner: RectCorner)
        case resizeTextHandle(initialItem: AnnotationItem, initialBounds: CGRect, corner: RectCorner)
        case resizeTextEdge(initialItem: AnnotationItem, initialBounds: CGRect, edge: BoxEdge)
        case moveArrowEndpoint(initialItem: AnnotationItem, isStart: Bool)
        case drawCrop
        case resizeCropHandle(initialCrop: CGRect, handle: CropHandle)
        case moveCrop(initialCrop: CGRect)
        case panCanvas
    }

    enum RectCorner {
        case topLeft, topRight, bottomLeft, bottomRight
    }

    enum BoxEdge {
        case top, bottom, left, right
    }

    enum CropHandle {
        case topLeft, topRight, bottomLeft, bottomRight
        case top, bottom, left, right
    }

    enum SelectionHandleHit {
        case arrowEndpoint(item: AnnotationItem, isStart: Bool)
        case rectCorner(item: AnnotationItem, corner: RectCorner)
        case textCorner(item: AnnotationItem, bounds: CGRect, corner: RectCorner)
        case textEdge(item: AnnotationItem, bounds: CGRect, edge: BoxEdge)
    }

    @Published var draftAnnotation: AnnotationItem? = nil
    @Published var draftCropRect: CGRect? = nil
    @Published var cachedPixelatedImage: CGImage? = nil
    @Published var hoveredAnnotationID: UUID? = nil
    @Published var currentCanvasCursor: NSCursor = .arrow
    @Published var isInspectingBeautify: Bool = false
    @Published var showShortcutsPopover: Bool = false
    @Published var savedDefaultBadge: Bool = false

    struct FilteredRedactCacheKey: Equatable {
        let rect: CGRect
        let style: RedactStyle
        let strength: RedactStrength
        let solidColor: RedactSolidColor
    }

    var dragStartPixel: CGPoint? = nil
    var dragMode: ActiveDragMode = .none
    var dragInitialAnnotations: [AnnotationItem]? = nil
    var dragInitialPan: CGSize = .zero
    var dragStartViewPoint: CGPoint? = nil
    var lastHoverViewPoint: CGPoint? = nil
    var cachedPixelateKey: [FilteredRedactCacheKey] = []
    var lastTapAnnotationID: UUID? = nil
    var lastTapTimestamp: TimeInterval = 0
    weak var shareAnchorView: NSView?
}

struct QuickScreenshotEditorView: View {
    @ObservedObject var session: ScreenshotEditorSession
    var tooltipController: EditorTooltipController? = nil
    var onCanvasAnchor: ((NSView) -> Void)? = nil
    let onCopy: () -> Void
    let onSave: () -> Void
    let onSaveAs: () -> Void
    let onShare: (NSView?) -> Void
    var onPin: () -> Void = {}
    var onCompressCopy: () -> Void = {}
    var onCompressSave: () -> Void = {}
    var onOpenInCompressor: () -> Void = {}
    let onAutoRedact: () -> Void
    let onCopyOCR: () -> Void
    let onRequestClose: () -> Void

    @ObservedObject var configManager = ConfigManager.shared
    @StateObject var uiState = QuickScreenshotEditorUIState()

    static let toolGroups: [[ScreenshotTool]] = [
        [.select],
        [.arrow, .rectangle, .ellipse, .highlighter],
        [.text, .step],
        [.redact, .crop]
    ]

    var body: some View {
        VStack(spacing: 0) {
            topToolbar
            Divider().opacity(0.6)
            canvasArea
            if !session.reviewItems.isEmpty {
                Divider().opacity(0.6)
                autoRedactReviewTray
            }
            Divider().opacity(0.6)
            bottomActionBar
        }
        .background(Color(red: 0.08, green: 0.09, blue: 0.11))
        .environment(\.editorTooltipController, tooltipController)
        .toolboxDarkAppearance()
        .onAppear {
            refreshPixelatedCacheIfNeeded()
        }
        .onChange(of: session.annotations) { _, _ in
            refreshPixelatedCacheIfNeeded()
        }
        .onChange(of: session.selectedAnnotationID) { _, newValue in
            if newValue != nil {
                uiState.isInspectingBeautify = false
            }
        }
        .onDisappear {
            PointerCursorNSView.activeDragCursor = nil
            tooltipController?.hide()
        }
    }

    // MARK: - Top Toolbar

    var topToolbar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                toolButtonsCluster

                Spacer(minLength: 8)

                HStack(spacing: 4) {
                    Button {
                        session.undo()
                    } label: {
                        Image(systemName: "arrow.uturn.backward")
                            .frame(width: 28, height: 26)
                    }
                    .buttonStyle(.bordered)
                    .disabled(!session.canUndo)
                    .editorTooltip("Undo (⌘ Z)")
                    .pointerCursor(session.canUndo)

                    Button {
                        session.redo()
                    } label: {
                        Image(systemName: "arrow.uturn.forward")
                            .frame(width: 28, height: 26)
                    }
                    .buttonStyle(.bordered)
                    .disabled(!session.canRedo)
                    .editorTooltip("Redo (⇧ ⌘ Z)")
                    .pointerCursor(session.canRedo)
                }

                Divider().frame(height: 18).opacity(0.45)

                HStack(spacing: 3) {
                    ForEach([CanvasZoomMode.fit, .percent100, .percent200], id: \.label) { mode in
                        let isSelected = session.zoomMode == mode
                        Button {
                            session.zoomMode = mode
                            if mode == .fit {
                                session.panOffset = .zero
                            }
                        } label: {
                            Text(mode.label)
                                .toolboxFont(.caption2.weight(.semibold))
                                .padding(.horizontal, 9)
                                .frame(height: 28)
                                .background(
                                    isSelected ? Color.white.opacity(0.20) : Color.white.opacity(0.05),
                                    in: RoundedRectangle(cornerRadius: 6)
                                )
                                .contentShape(RoundedRectangle(cornerRadius: 6))
                        }
                        .buttonStyle(.plain)
                        .fixedSize(horizontal: true, vertical: false)
                        .focusEffectDisabled()
                        .editorTooltip(mode == .fit ? "Zoom to Fit (⌘ 0 · Pinch or ⇧-Scroll to zoom)" : "Zoom to \(mode.label)")
                        .pointerCursor()
                    }

                    if case .custom = session.zoomMode {
                        Text(session.zoomMode.label)
                            .toolboxFont(.caption2.monospacedDigit().weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .frame(height: 28)
                            .background(Color.white.opacity(0.20), in: RoundedRectangle(cornerRadius: 6))
                            .fixedSize(horizontal: true, vertical: false)
                            .help("Current custom zoom (Pinch or ⇧-Scroll to adjust)")
                    }
                }

                Button {
                    uiState.showShortcutsPopover.toggle()
                } label: {
                    Image(systemName: "questionmark.circle")
                        .toolboxFont(.system(size: 14, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 30, height: 28)
                        .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 6))
                        .contentShape(RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
                .focusEffectDisabled()
                .editorTooltip("Keyboard Shortcuts & Zoom Controls")
                .pointerCursor()
                .popover(isPresented: $uiState.showShortcutsPopover, arrowEdge: .bottom) {
                    shortcutsPopoverContent
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            Divider().opacity(0.35)

            contextualInspectorBar
                .frame(minHeight: 36)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
        }
        .background(Color(red: 0.11, green: 0.12, blue: 0.15))
    }

    var toolButtonsCluster: some View {
        HStack(spacing: 5) {
            ForEach(Array(Self.toolGroups.enumerated()), id: \.offset) { groupIdx, group in
                if groupIdx > 0 {
                    Divider().frame(height: 20).opacity(0.45)
                }
                HStack(spacing: 3) {
                    ForEach(group) { tool in
                        toolIconButton(for: tool)
                    }
                }
            }

            Divider().frame(height: 20).opacity(0.45)
            beautifyToolbarButton
        }
    }

    func toolIconButton(for tool: ScreenshotTool) -> some View {
        let selected = !uiState.isInspectingBeautify && session.activeTool == tool
        let fg: Color = selected ? .white : .primary.opacity(0.86)
        let bg: Color = selected ? .white.opacity(0.20) : .white.opacity(0.04)
        let border: Color = selected ? .white.opacity(0.32) : .clear

        return Button {
            uiState.isInspectingBeautify = false
            session.selectTool(tool)
        } label: {
            Image(systemName: tool.symbolName)
                .toolboxFont(.system(size: 14, weight: .semibold))
                .frame(width: 36, height: 32)
                .foregroundStyle(fg)
                .background(bg, in: RoundedRectangle(cornerRadius: 7))
                .overlay(
                    RoundedRectangle(cornerRadius: 7)
                        .strokeBorder(border, lineWidth: 0.9)
                )
                .contentShape(RoundedRectangle(cornerRadius: 7))
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .editorTooltip("\(tool.label) (\(tool.shortcutKey))")
        .pointerCursor()
    }

    var beautifyToolbarButton: some View {
        let inspecting = uiState.isInspectingBeautify
        let enabled = session.beautify.enabled
        let fg: Color = (inspecting || enabled) ? .white : .primary.opacity(0.86)
        let bg: Color = inspecting ? .white.opacity(0.20) : (enabled ? .blue.opacity(0.26) : .white.opacity(0.05))
        let border: Color = inspecting ? .white.opacity(0.32) : (enabled ? .blue.opacity(0.45) : .white.opacity(0.08))

        return Button {
            if uiState.isInspectingBeautify {
                uiState.isInspectingBeautify = false
            } else {
                uiState.isInspectingBeautify = true
                if !session.beautify.enabled {
                    session.updateBeautify { $0.enabled = true }
                }
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "sparkles.rectangle.stack")
                    .toolboxFont(.system(size: 13, weight: .semibold))
                Text("Beautify")
                    .toolboxFont(.caption.weight(.medium))
                    .lineLimit(1)
                if enabled {
                    Circle()
                        .fill(Color.green)
                        .frame(width: 6, height: 6)
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 32)
            .foregroundStyle(fg)
            .background(bg, in: RoundedRectangle(cornerRadius: 7))
            .overlay(
                RoundedRectangle(cornerRadius: 7)
                    .strokeBorder(border, lineWidth: 0.9)
            )
            .contentShape(RoundedRectangle(cornerRadius: 7))
        }
        .buttonStyle(.plain)
        .fixedSize(horizontal: true, vertical: false)
        .focusEffectDisabled()
        .editorTooltip("Beautify backdrop & rounded frame (B)")
        .pointerCursor()
    }

    var shortcutsPopoverContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Quick Editor Shortcuts")
                .toolboxFont(.caption.weight(.bold))
                .foregroundStyle(.primary)

            HStack(alignment: .top, spacing: 20) {
                VStack(alignment: .leading, spacing: 4) {
                    shortcutRow("S", "Select / Pan")
                    shortcutRow("A", "Arrow / Line")
                    shortcutRow("R", "Rectangle / Spotlight")
                    shortcutRow("E", "Ellipse / Spotlight")
                    shortcutRow("H", "Highlight")
                    shortcutRow("T", "Text Callout")
                    shortcutRow("N", "Number Badge")
                    shortcutRow("X", "Redact / Erase")
                    shortcutRow("C", "Crop")
                }
                VStack(alignment: .leading, spacing: 4) {
                    shortcutRow("B", "Toggle Beautify")
                    shortcutRow("Pinch / ⇧ Scroll", "Zoom Canvas")
                    shortcutRow("⇧ Drag", "Snap 45° / Square")
                    shortcutRow("⌘ D", "Duplicate Selected")
                    shortcutRow("⌘ P", "Pin on Screen")
                    shortcutRow("⌘ [ / ]", "Back / Front")
                    shortcutRow("Arrows", "Nudge 1px (⇧ 10px)")
                    shortcutRow("⌘ Z / ⇧⌘Z", "Undo / Redo")
                    shortcutRow("⌘ C / ⏎", "Copy Screenshot")
                    shortcutRow("⌘ S", "Quick Save")
                }
            }
        }
        .padding(14)
        .frame(width: 380)
        .toolboxDarkAppearance()
    }

    func shortcutRow(_ keys: String, _ desc: String) -> some View {
        HStack(spacing: 8) {
            Text(keys)
                .toolboxFont(.caption2.monospaced().weight(.semibold))
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .background(Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 4))
                .frame(minWidth: 56, alignment: .center)
            Text(desc)
                .toolboxFont(.caption2)
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
    }


    // MARK: - Auto-Redact Review Tray

    var autoRedactReviewTray: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "eye.slash.fill")
                        .foregroundStyle(Color.toolboxWarning)
                        .toolboxFont(.caption.weight(.semibold))
                    Text("Auto-Redact Review")
                        .toolboxFont(.caption.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text("\(session.reviewItems.count)")
                        .toolboxFont(.caption2.monospacedDigit().weight(.bold))
                        .foregroundStyle(Color.toolboxWarning)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.toolboxWarning.opacity(0.16), in: Capsule())
                }

                HStack(spacing: 4) {
                    Image(systemName: "lock.shield.fill")
                        .foregroundStyle(.green)
                        .toolboxFont(.system(size: 10.5, weight: .semibold))
                    Text("On-device Apple Vision · Flattened on export")
                        .toolboxFont(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Color.white.opacity(0.05), in: Capsule())
                .editorTooltip("100% on-device Apple Vision (no uploads) · Flattened on export")

                Spacer()

                Button {
                    session.keepAllReviewItems()
                } label: {
                    Label("Keep All", systemImage: "checkmark")
                        .toolboxFont(.caption2.weight(.medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .editorTooltip("Accept all Auto-Redact boxes and close review")
                .pointerCursor()

                Button(role: .destructive) {
                    session.undoAllReviewItems()
                } label: {
                    Text("Undo All")
                        .toolboxFont(.caption2.weight(.medium))
                }
                .buttonStyle(.toolboxDestructive)
                .controlSize(.small)
                .editorTooltip("Remove all suggested Auto-Redact boxes")
                .pointerCursor()
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(session.reviewItems) { item in
                        let isSelected = (session.selectedAnnotationID == item.annotationID)
                        let isHovered = (uiState.hoveredAnnotationID == item.annotationID)
                        HStack(spacing: 8) {
                            Button {
                                session.selectedAnnotationID = isSelected ? nil : item.annotationID
                            } label: {
                                HStack(spacing: 8) {
                                    ZStack {
                                        Circle()
                                            .fill(Color.toolboxWarning.opacity(0.15))
                                            .frame(width: 24, height: 24)
                                        Image(systemName: item.category.symbolName)
                                            .toolboxFont(.system(size: 10.5, weight: .semibold))
                                            .foregroundStyle(Color.toolboxWarning)
                                    }

                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 5) {
                                            Text(item.category.label)
                                                .toolboxFont(.caption2.weight(.semibold))
                                                .foregroundStyle(.primary)
                                            Text("\(Int((item.confidence * 100).rounded()))%")
                                                .toolboxFont(.caption2.monospacedDigit())
                                                .foregroundStyle(.secondary)
                                        }
                                        Text(item.maskedSnippet)
                                            .toolboxFont(.caption2.monospaced())
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .focusEffectDisabled()
                            .editorTooltip(isSelected ? "Click to deselect" : "Click to select this redaction on the canvas")
                            .pointerCursor()

                            HStack(spacing: 5) {
                                Button {
                                    session.selectedAnnotationID = item.annotationID
                                    session.keepReviewItem(item)
                                } label: {
                                    Image(systemName: "checkmark")
                                        .toolboxFont(.system(size: 10, weight: .bold))
                                        .foregroundStyle(.green)
                                        .frame(width: 24, height: 24)
                                        .background(Color.green.opacity(0.16), in: RoundedRectangle(cornerRadius: 6))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 6)
                                                .strokeBorder(Color.green.opacity(0.32), lineWidth: 0.75)
                                        )
                                        .contentShape(RoundedRectangle(cornerRadius: 6))
                                }
                                .buttonStyle(.plain)
                                .focusEffectDisabled()
                                .editorTooltip("Keep redaction")
                                .pointerCursor()

                                Button {
                                    session.removeReviewItem(item)
                                } label: {
                                    Image(systemName: "xmark")
                                        .toolboxFont(.system(size: 10, weight: .bold))
                                        .foregroundStyle(.red)
                                        .frame(width: 24, height: 24)
                                        .background(Color.red.opacity(0.14), in: RoundedRectangle(cornerRadius: 6))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 6)
                                                .strokeBorder(Color.red.opacity(0.30), lineWidth: 0.75)
                                        )
                                        .contentShape(RoundedRectangle(cornerRadius: 6))
                                }
                                .buttonStyle(.plain)
                                .focusEffectDisabled()
                                .editorTooltip("Remove false positive")
                                .pointerCursor()
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(
                            isSelected ? Color.blue.opacity(0.16)
                            : (isHovered ? Color.white.opacity(0.10) : Color.white.opacity(0.06)),
                            in: RoundedRectangle(cornerRadius: 10)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                                .strokeBorder(
                                    isSelected ? Color.blue.opacity(0.85)
                                    : (isHovered ? Color.orange.opacity(0.55) : Color.white.opacity(0.12)),
                                    lineWidth: isSelected ? 1.25 : 0.75
                                )
                        )
                        .onHover { hovering in
                            if hovering {
                                uiState.hoveredAnnotationID = item.annotationID
                            } else if uiState.hoveredAnnotationID == item.annotationID {
                                uiState.hoveredAnnotationID = nil
                            }
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(Color(red: 0.105, green: 0.112, blue: 0.132))
        .overlay(alignment: .top) {
            Divider().opacity(0.35)
        }
    }

    // MARK: - Bottom Action Bar

    // MARK: - Compressed Size Preview

    private static let byteFormatter: ByteCountFormatter = {
        let f = ByteCountFormatter()
        f.countStyle = .file
        f.allowedUnits = [.useKB, .useMB]
        return f
    }()

    private var compressedSizePreviewLabel: some View {
        Group {
            // Diagnostic/snapshot runs never schedule the background estimate, so don't show a
            // permanent "estimating…" placeholder there.
            if PermissionsManager.isRunningInDiagnosticMode {
                EmptyView()
            } else if let compressed = session.compressedSizeBytes {
                let text = Self.byteFormatter.string(fromByteCount: Int64(compressed))
                if session.compressionWouldBeNoOp {
                    Text("already optimized · \(text)")
                        .toolboxFont(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                } else {
                    let fmt = session.compressedFormatLabel.map { " · \($0)" } ?? ""
                    Text("~\(text) smart\(fmt)")
                        .toolboxFont(.caption.monospacedDigit())
                        .foregroundStyle(.orange)
                }
            } else if session.compressedEstimateFailed {
                Text("size unavailable")
                    .toolboxFont(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            } else {
                Text("estimating…")
                    .toolboxFont(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var compressCopyMenuTitle: String {
        session.compressionWouldBeNoOp ? "Smart Compress & Copy (no gain)" : "Smart Compress & Copy"
    }

    private var compressMenuTooltip: String {
        if let compressed = session.compressedSizeBytes {
            let text = Self.byteFormatter.string(fromByteCount: Int64(compressed))
            if session.compressionWouldBeNoOp {
                return "Already optimized (~\(text)); copying the lossless original"
            }
            let fmt = session.compressedFormatLabel.map { " as \($0)" } ?? ""
            return "Best-practice auto-compress to ~\(text)\(fmt). Text may soften slightly (or use Image Studio for full control)"
        }
        return "Best-practice auto-compress & copy (or choose Save / Open in Image Studio)"
    }

    var bottomActionBar: some View {
        HStack(spacing: 10) {
            Button {
                onAutoRedact()
            } label: {
                HStack(spacing: 6) {
                    if session.isRunningAutoRedact {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "eye.slash.fill")
                    }
                    Text(session.isRunningAutoRedact ? "Scanning…" : "Auto-Redact")
                }
            }
            .buttonStyle(.bordered)
            .disabled(session.isRunningAutoRedact || session.baseImage == nil)
            .editorTooltip("On-device Apple Vision · Auto-redact keys, codes & PII")
            .pointerCursor(!session.isRunningAutoRedact)

            Button {
                onCopyOCR()
            } label: {
                HStack(spacing: 6) {
                    if session.isRunningOCR {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "text.viewfinder")
                    }
                    Text(session.isRunningOCR ? "Reading…" : "Copy Text (OCR)")
                }
            }
            .buttonStyle(.bordered)
            .disabled(session.isRunningOCR || session.baseImage == nil)
            .editorTooltip("Extract text or QR payloads with Apple Vision")
            .pointerCursor(!session.isRunningOCR)

            Spacer()

            let baseOutputSize = session.cropRect?.size ?? session.imagePixelSize
            let padExtra = (session.beautify.enabled && session.beautify.backdrop != .none)
                ? session.beautify.padding.rounded() * 2
                : 0
            VStack(alignment: .trailing, spacing: 2) {
                Text("\(Int(baseOutputSize.width + padExtra)) × \(Int(baseOutputSize.height + padExtra)) px")
                    .toolboxFont(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                compressedSizePreviewLabel
            }

            Button {
                onPin()
            } label: {
                Label("Pin", systemImage: "pin")
            }
            .buttonStyle(.bordered)
            .editorTooltip("Pin floating reference window (⌘ P)")
            .pointerCursor()

            Menu {
                Button {
                    onCompressCopy()
                } label: {
                    Label(compressCopyMenuTitle, systemImage: "doc.on.clipboard")
                }
                Button {
                    onCompressSave()
                } label: {
                    Label("Smart Save", systemImage: "square.and.arrow.down")
                }
                Divider()
                Button {
                    onOpenInCompressor()
                } label: {
                    Label("Open in Image Studio…", systemImage: "photo.badge.arrow.down")
                }
            } label: {
                Label("Compress", systemImage: "photo.badge.arrow.down")
            } primaryAction: {
                onCompressCopy()
            }
            .buttonStyle(.bordered)
            .fixedSize(horizontal: true, vertical: false)
            .editorTooltip(compressMenuTooltip)
            .pointerCursor()

            Button {
                onShare(uiState.shareAnchorView)
            } label: {
                Label("Share", systemImage: "square.and.arrow.up")
            }
            .buttonStyle(.bordered)
            .background(ShareAnchorReader { view in
                uiState.shareAnchorView = view
            })
            .editorTooltip("Share via AirDrop, Mail, or Messages")
            .pointerCursor()

            Button {
                onSaveAs()
            } label: {
                Text("Save As…")
            }
            .buttonStyle(.bordered)
            .editorTooltip("Save to a chosen folder (⇧ ⌘ S)")
            .pointerCursor()

            Button {
                onSave()
            } label: {
                Label("Save", systemImage: "square.and.arrow.down")
            }
            .buttonStyle(.bordered)
            .editorTooltip("Save directly to your configured folder (⌘ S)")
            .pointerCursor()

            let closeAfterCopy = configManager.config.quickScreenshot.closeEditorAfterCopy
            Button {
                onCopy()
            } label: {
                Label(closeAfterCopy ? "Copy & Close" : "Copy", systemImage: "doc.on.clipboard.fill")
            }
            .buttonStyle(.toolboxProminent(.red))
            .fixedSize(horizontal: true, vertical: false)
            .editorTooltip(closeAfterCopy
                  ? "Copy flattened screenshot to clipboard and close editor (⌘ C / Return)"
                  : "Copy flattened screenshot to clipboard (⌘ C / Return)")
            .pointerCursor()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Color(red: 0.11, green: 0.12, blue: 0.15))
    }

}
