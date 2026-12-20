import AppKit
import Carbon
import CoreText
import SwiftUI
import UniformTypeIdentifiers

/// Activating, key-capable window for the Quick Screenshot editor (unlike `.nonactivatingPanel` popovers)
/// so single-key tool shortcuts (`S/A/R/E/H/T/N/X/C`), `⌘Z`, `⌘C`, `⌘S`, and inline text callouts work naturally.
final class QuickScreenshotEditorWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func cursorUpdate(with event: NSEvent) {
        if PointerCursorNSView.handleCursorUpdate(in: self) {
            return
        }
        super.cursorUpdate(with: event)
    }
}

@MainActor
final class QuickScreenshotEditorWindowController: NSObject, NSWindowDelegate {
    let session: ScreenshotEditorSession
    let previousFrontmostApp: NSRunningApplication?
    /// The capture started while the Dashboard was focused, so closing goes back to it.
    let openedFromDashboard: Bool
    private var config: QuickScreenshotConfig
    private let onClosed: (QuickScreenshotEditorWindowController) -> Void

    private var editorWindow: QuickScreenshotEditorWindow?
    private let tooltipController = EditorTooltipController()
    nonisolated(unsafe) private var keyMonitor: Any?
    nonisolated(unsafe) private var magnifyMonitor: Any?
    nonisolated(unsafe) private var scrollMonitor: Any?
    private var isClosingBypassConfirm = false
    private weak var shareAnchorView: NSView?
    private weak var canvasAnchorView: NSView?

    init(
        image: CGImage,
        config: QuickScreenshotConfig,
        previousFrontmostApp: NSRunningApplication? = nil,
        openedFromDashboard: Bool = false,
        onClosed: @escaping (QuickScreenshotEditorWindowController) -> Void
    ) {
        self.session = ScreenshotEditorSession(
            image: image,
            config: config
        )
        self.previousFrontmostApp = previousFrontmostApp
        self.openedFromDashboard = openedFromDashboard
        self.config = config
        self.onClosed = onClosed
        super.init()

        self.session.onPresetsChanged = { presets, activeTool in
            var live = ConfigManager.shared.config.quickScreenshot
            guard live.rememberLastToolSettings else { return }
            var changed = false
            if live.toolPresets != presets {
                live.toolPresets = presets
                changed = true
            }
            if live.lastUsedTool != activeTool {
                live.lastUsedTool = activeTool
                changed = true
            }
            if changed {
                ConfigManager.shared.config.quickScreenshot = live
            }
        }
    }

    deinit {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
        }
        if let magnifyMonitor {
            NSEvent.removeMonitor(magnifyMonitor)
        }
        if let scrollMonitor {
            NSEvent.removeMonitor(scrollMonitor)
        }
    }

    var window: NSWindow? { editorWindow }

    func presentEditor() {
        let win = ensureWindow()
        win.makeKeyAndOrderFront(nil)
        if previousFrontmostApp != nil {
            // Activate without `.activateAllWindows` so capturing from another app opens ONLY the
            // Screenshot Editor; DashboardStackGuard keeps an open Dashboard where it was.
            NSApp.activate()
            win.makeKeyAndOrderFront(nil)
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
        installKeyMonitor(for: win)
        DispatchQueue.main.async { [weak win] in
            if let win, win.isVisible {
                PointerCursorNSView.syncCursor(in: win)
            }
        }
    }

    func showWindow(_ sender: Any?) {
        presentEditor()
    }

    func forceClose() {
        isClosingBypassConfirm = true
        if let win = editorWindow {
            win.close()
        } else {
            session.releaseImageMemory()
            onClosed(self)
        }
    }

    private func ensureWindow() -> QuickScreenshotEditorWindow {
        if let editorWindow {
            return editorWindow
        }

        let initialSize = Self.recommendedWindowSize(for: session.imagePixelSize)
        let win = QuickScreenshotEditorWindow(
            contentRect: NSRect(origin: .zero, size: initialSize),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        win.title = "Quick Screenshot · \(Int(session.imagePixelSize.width)) × \(Int(session.imagePixelSize.height)) px"
        win.titlebarAppearsTransparent = true
        win.isMovableByWindowBackground = false
        win.minSize = NSSize(width: 820, height: 520)
        win.isReleasedWhenClosed = false
        win.delegate = self
        ToolboxTheme.applyDarkAppearance(to: win)

        let rootView = QuickScreenshotEditorView(
            session: session,
            tooltipController: tooltipController,
            onCanvasAnchor: { [weak self] view in self?.canvasAnchorView = view },
            onCopy: { [weak self] in self?.copyFlattenedToClipboard() },
            onSave: { [weak self] in self?.quickSave() },
            onSaveAs: { [weak self] in self?.saveAsWithPanel() },
            onShare: { [weak self] anchor in self?.shareFlattened(from: anchor) },
            onPin: { [weak self] in self?.pinFlattenedToScreen() },
            onCompressCopy: { [weak self] in self?.compressAndCopyFlattened() },
            onCompressSave: { [weak self] in self?.compressAndSaveFlattened() },
            onOpenInCompressor: { [weak self] in self?.openFlattenedInImageCompressor() },
            onAutoRedact: { [weak self] in self?.runAutoRedact() },
            onCopyOCR: { [weak self] in self?.runOCRCopy() },
            onRequestClose: { [weak self] in self?.requestClose() }
        )
        let hosting = PointerCursorHostingView(rootView: rootView)
        win.contentView = hosting
        win.center()
        self.editorWindow = win
        return win
    }

    static func recommendedWindowSize(for pixelSize: CGSize) -> NSSize {
        let screenFrame = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let maxW = max(960, screenFrame.width * 0.90)
        let maxH = max(640, screenFrame.height * 0.88)
        let aspect = pixelSize.height > 0 ? (pixelSize.width / pixelSize.height) : 1.5
        let targetW = min(maxW, max(1120, pixelSize.width * 0.68 + 180))
        let targetH = min(maxH, max(740, targetW / max(0.5, aspect) + 180))
        return NSSize(width: round(targetW), height: round(targetH))
    }

    // MARK: - Window Close & Unsaved Protection

    func requestClose() {
        guard let win = editorWindow else { return }
        if !session.hasUnexportedChanges {
            win.close()
            return
        }
        presentUnsavedChangesAlert(for: win)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if isClosingBypassConfirm || !session.hasUnexportedChanges {
            return true
        }
        presentUnsavedChangesAlert(for: sender)
        return false
    }

    func windowWillClose(_ notification: Notification) {
        // Runs while this editor is still key, before AppKit promotes another window in its place.
        handOffFocusBeforeLeaving(notification.object as? NSWindow)
        PointerCursorNSView.activeDragCursor = nil
        tooltipController.hide()
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
        if let magnifyMonitor {
            NSEvent.removeMonitor(magnifyMonitor)
            self.magnifyMonitor = nil
        }
        if let scrollMonitor {
            NSEvent.removeMonitor(scrollMonitor)
            self.scrollMonitor = nil
        }
        session.releaseImageMemory()
        editorWindow?.contentView = nil
        editorWindow = nil
        onClosed(self)
    }

    func windowWillMiniaturize(_ notification: Notification) {
        handOffFocusBeforeLeaving(notification.object as? NSWindow)
    }

    /// Keeps AppKit from raising the Dashboard when this editor closes or minimizes. Focus goes to
    /// another open editor, else back to where the capture started (the Dashboard or another app).
    private func handOffFocusBeforeLeaving(_ leavingWindow: NSWindow?) {
        guard !PermissionsManager.isRunningInDiagnosticMode, let leavingWindow else { return }
        let otherEditorVisible = ModuleRegistry.shared.quickScreenshot.hasVisibleEditor(excluding: self)
        let origin = otherEditorVisible
            ? DashboardStackGuard.FocusOrigin(fromDashboard: false, returnApp: nil)
            : DashboardStackGuard.FocusOrigin(fromDashboard: openedFromDashboard, returnApp: previousFrontmostApp)
        MainWindowController.shared.stackGuard.handOffFocus(hiding: leavingWindow, origin: origin)
    }

    private func presentUnsavedChangesAlert(for win: NSWindow) {
        let alert = NSAlert()
        alert.messageText = "Close without copying or saving?"
        alert.informativeText = "You have unexported annotations or redactions on this screenshot."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Copy & Close")
        alert.addButton(withTitle: "Discard")
        alert.addButton(withTitle: "Cancel")
        ToolboxTheme.applyDarkAppearance(to: alert.window)

        alert.beginSheetModal(for: win) { [weak self] response in
            Task { @MainActor [weak self] in
                guard let self else { return }
                switch response {
                case .alertFirstButtonReturn:
                    if self.copyFlattenedToClipboard(forceCloseIgnorePreference: true) {
                        self.forceClose()
                    }
                case .alertSecondButtonReturn:
                    self.forceClose()
                default:
                    break
                }
            }
        }
    }

    // MARK: - Actions

    @discardableResult
    func copyFlattenedToClipboard(forceCloseIgnorePreference: Bool = false) -> Bool {
        session.finishTextEditing()
        guard let base = session.baseImage,
              let flattened = ScreenshotRenderer.render(
                baseImage: base,
                annotations: session.annotations,
                cropRect: session.cropRect,
                beautify: session.beautify
              ) else {
            return false
        }
        let ok = ScreenshotRenderer.copyToPasteboard(flattened)
        if ok {
            let redactCount = session.annotations.filter { $0.kind == .redact }.count
            DeveloperEventLog.shared.record(
                .quickScreenshot,
                "Copied screenshot to clipboard",
                detail: "\(flattened.width)x\(flattened.height) px, \(session.annotations.count) annotations (\(redactCount) redactions)"
            )
            session.markExported()
            if ConfigManager.shared.config.quickScreenshot.showToast {
                HUDToast.shared.show(
                    title: "Copied screenshot to clipboard",
                    symbol: "doc.on.clipboard.fill",
                    tint: .red
                )
            }
            if !forceCloseIgnorePreference && ConfigManager.shared.config.quickScreenshot.closeEditorAfterCopy {
                forceClose()
            }
        }
        return ok
    }

    func quickSave() {
        session.finishTextEditing()
        guard let base = session.baseImage,
              let flattened = ScreenshotRenderer.render(
                baseImage: base,
                annotations: session.annotations,
                cropRect: session.cropRect,
                beautify: session.beautify
              ) else {
            return
        }
        let liveConfig = ConfigManager.shared.config.quickScreenshot
        switch ScreenshotRenderer.saveToDirectory(
            flattened,
            format: liveConfig.saveFormat,
            jpegQuality: liveConfig.jpegQuality,
            directoryPath: liveConfig.defaultSaveDirectory
        ) {
        case .success(let savedURL):
            session.markExported()
            if liveConfig.showToast {
                HUDToast.shared.show(
                    title: "Saved \(savedURL.lastPathComponent)",
                    symbol: "checkmark.circle.fill",
                    tint: .green
                )
            }
        case .failure(let err):
            HUDToast.shared.show(
                title: "Save failed: \(err.localizedDescription)",
                symbol: "exclamationmark.triangle.fill",
                tint: .toolboxWarning
            )
        }
    }

    func saveAsWithPanel() {
        session.finishTextEditing()
        guard let base = session.baseImage,
              let flattened = ScreenshotRenderer.render(
                baseImage: base,
                annotations: session.annotations,
                cropRect: session.cropRect,
                beautify: session.beautify
              ) else {
            return
        }
        let liveConfig = ConfigManager.shared.config.quickScreenshot
        let panel = NSSavePanel()
        panel.allowedContentTypes = liveConfig.saveFormat == .png ? [.png] : [.jpeg]
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = ScreenshotRenderer.defaultFilename(format: liveConfig.saveFormat)
        let expandedDir = (liveConfig.defaultSaveDirectory as NSString).expandingTildeInPath
        panel.directoryURL = URL(fileURLWithPath: expandedDir, isDirectory: true)

        let finish: (NSApplication.ModalResponse) -> Void = { [weak self] response in
            guard response == .OK, let targetURL = panel.url else { return }
            do {
                try ScreenshotRenderer.writeImage(
                    flattened,
                    to: targetURL,
                    format: liveConfig.saveFormat,
                    jpegQuality: liveConfig.jpegQuality
                )
                self?.session.markExported()
                if liveConfig.showToast {
                    HUDToast.shared.show(
                        title: "Saved \(targetURL.lastPathComponent)",
                        symbol: "checkmark.circle.fill",
                        tint: .green
                    )
                }
            } catch {
                HUDToast.shared.show(
                    title: "Save failed: \(error.localizedDescription)",
                    symbol: "exclamationmark.triangle.fill",
                    tint: .toolboxWarning
                )
            }
        }

        if let win = editorWindow {
            panel.beginSheetModal(for: win, completionHandler: finish)
        } else {
            finish(panel.runModal())
        }
    }

    func shareFlattened(from anchorView: NSView?) {
        session.finishTextEditing()
        guard let base = session.baseImage,
              let flattened = ScreenshotRenderer.render(
                baseImage: base,
                annotations: session.annotations,
                cropRect: session.cropRect,
                beautify: session.beautify
              ) else {
            return
        }
        let nsImage = NSImage(
            cgImage: flattened,
            size: NSSize(width: flattened.width, height: flattened.height)
        )
        let picker = NSSharingServicePicker(items: [nsImage])
        if let anchorView {
            picker.show(relativeTo: anchorView.bounds, of: anchorView, preferredEdge: .minY)
        } else if let contentView = editorWindow?.contentView {
            let rect = NSRect(x: contentView.bounds.midX - 40, y: 12, width: 80, height: 32)
            picker.show(relativeTo: rect, of: contentView, preferredEdge: .minY)
        }
    }

    func pinFlattenedToScreen() {
        session.finishTextEditing()
        guard let base = session.baseImage,
              let flattened = ScreenshotRenderer.render(
                baseImage: base,
                annotations: session.annotations,
                cropRect: session.cropRect,
                beautify: session.beautify
              ) else {
            return
        }
        ModuleRegistry.shared.quickScreenshot.pinScreenshot(flattened)
        session.markExported()
        if ConfigManager.shared.config.quickScreenshot.showToast {
            HUDToast.shared.show(
                title: "Pinned screenshot on screen",
                symbol: "pin.fill",
                tint: .red
            )
        }
    }

    func compressAndCopyFlattened() {
        session.finishTextEditing()
        guard let base = session.baseImage,
              let flattened = ScreenshotRenderer.render(
                baseImage: base,
                annotations: session.annotations,
                cropRect: session.cropRect,
                beautify: session.beautify
              ) else {
            return
        }
        let outcome = ModuleRegistry.shared.imageCompressor.smartCompressAndCopy(
            cgImage: flattened,
            sourceLabel: "Quick Screenshot",
            reuseEstimate: session.lastSmartEstimate
        )
        if outcome.copied {
            session.markExported()
            // A no-op pass ("Already optimized": nothing could be shrunk) should not auto-close
            // the editor, since the user gets no new artifact and the press feels like a no-op.
            if outcome.didWin && ConfigManager.shared.config.quickScreenshot.closeEditorAfterCopy {
                forceClose()
            }
        }
    }

    func compressAndSaveFlattened() {
        session.finishTextEditing()
        guard let base = session.baseImage,
              let flattened = ScreenshotRenderer.render(
                baseImage: base,
                annotations: session.annotations,
                cropRect: session.cropRect,
                beautify: session.beautify
              ) else {
            return
        }
        let liveConfig = ConfigManager.shared.config.quickScreenshot
        let defaultName = (ScreenshotRenderer.defaultFilename(format: liveConfig.saveFormat) as NSString)
            .deletingPathExtension
        switch ModuleRegistry.shared.imageCompressor.smartCompressAndSave(
            cgImage: flattened,
            directoryPath: liveConfig.defaultSaveDirectory,
            filenameStem: defaultName,
            reuseEstimate: session.lastSmartEstimate
        ) {
        case .success:
            session.markExported()
        case .failure(let err):
            HUDToast.shared.show(
                title: "Save failed: \(err.localizedDescription)",
                symbol: "exclamationmark.triangle.fill",
                tint: .toolboxWarning
            )
        }
    }

    func openFlattenedInImageCompressor() {
        session.finishTextEditing()
        guard let base = session.baseImage,
              let flattened = ScreenshotRenderer.render(
                baseImage: base,
                annotations: session.annotations,
                cropRect: session.cropRect,
                beautify: session.beautify
              ) else {
            return
        }
        let liveConfig = ConfigManager.shared.config.quickScreenshot
        let title = (ScreenshotRenderer.defaultFilename(format: liveConfig.saveFormat) as NSString)
            .deletingPathExtension
        ModuleRegistry.shared.imageCompressor.open(
            with: flattened,
            title: title,
            previousFrontmostApp: previousFrontmostApp
        )
        session.markExported()
    }

    func runAutoRedact() {
        guard !session.isRunningAutoRedact, let base = session.baseImage else { return }
        session.isRunningAutoRedact = true
        let imageBox = ImageBox(image: base)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let matches = ScreenshotAutoRedactor.scanImage(imageBox.image)
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.session.isRunningAutoRedact = false
                if matches.isEmpty {
                    HUDToast.shared.show(
                        title: "No secrets or PII detected",
                        symbol: "checkmark.shield",
                        tint: .green
                    )
                } else {
                    let addedCount = self.session.applyAutoRedactSuggestions(matches)
                    if addedCount == 0 {
                        HUDToast.shared.show(
                            title: "All detected secrets are already redacted",
                            symbol: "checkmark.shield",
                            tint: .green
                        )
                    } else {
                        HUDToast.shared.show(
                            title: "Found \(addedCount) sensitive item\(addedCount == 1 ? "" : "s") to review",
                            symbol: "eye.slash.fill",
                            tint: .toolboxWarning
                        )
                    }
                }
            }
        }
    }

    func runOCRCopy() {
        guard !session.isRunningOCR, let base = session.baseImage else { return }
        session.isRunningOCR = true
        let cropRect = session.cropRect
        let box = ImageBox(image: base)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let cropped: CGImage
            if let cropRect {
                let bounds = CGRect(x: 0, y: 0, width: box.image.width, height: box.image.height)
                let clamped = cropRect.standardized.integral.intersection(bounds)
                cropped = (!clamped.isNull ? box.image.cropping(to: clamped) : nil) ?? box.image
            } else {
                cropped = box.image
            }
            let prepared = ScreenOCREngine.prepareImage(cropped)
            let result = ScreenOCREngine.recognize(
                in: prepared,
                preserveLineBreaks: true,
                detectBarcodes: true
            )
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.session.isRunningOCR = false
                guard !result.isEmpty else {
                    HUDToast.shared.show(
                        title: "No text found in screenshot",
                        symbol: "text.viewfinder",
                        tint: .toolboxWarning
                    )
                    return
                }
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(result.clipboardString, forType: .string)
                HUDToast.shared.show(
                    title: result.toastSummary,
                    symbol: result.qrPayloads.isEmpty ? "text.viewfinder" : "qrcode",
                    tint: .mint
                )
            }
        }
    }

    // MARK: - Keyboard Shortcuts & Trackpad Zoom

    private func installKeyMonitor(for window: QuickScreenshotEditorWindow) {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
        }
        if let magnifyMonitor {
            NSEvent.removeMonitor(magnifyMonitor)
        }
        if let scrollMonitor {
            NSEvent.removeMonitor(scrollMonitor)
        }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self, weak window] event in
            guard let self, let window, event.window === window else { return event }
            return self.handleKeyDown(event)
        }
        magnifyMonitor = NSEvent.addLocalMonitorForEvents(matching: .magnify) { [weak self, weak window] event in
            guard let self, let window, event.window === window else { return event }
            return self.handleMagnify(event)
        }
        scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self, weak window] event in
            guard let self, let window, event.window === window else { return event }
            return self.handleScrollWheel(event)
        }
    }

    private func canvasMetricsForEvent(_ event: NSEvent) -> (anchor: CGPoint, viewportSize: CGSize, fitScale: CGFloat)? {
        guard let canvasView = canvasAnchorView else { return nil }
        let local = canvasView.convert(event.locationInWindow, from: nil)
        guard canvasView.bounds.contains(local) else { return nil }
        let viewportSize = canvasView.bounds.size
        guard viewportSize.width > 10, viewportSize.height > 10 else { return nil }

        let anchor = CGPoint(x: local.x, y: canvasView.bounds.height - local.y)
        let isEditingCrop = (session.activeTool == .crop)
        let beautifyActive = session.beautify.enabled && session.beautify.backdrop != .none && !isEditingCrop
        let beautifyPadPx = beautifyActive ? session.beautify.padding : 0
        let fitTargetSize = CGSize(
            width: session.imagePixelSize.width + beautifyPadPx * 2,
            height: session.imagePixelSize.height + beautifyPadPx * 2
        )
        let fitScale = CanvasCoordinateMapper.fitScale(imageSize: fitTargetSize, viewportSize: viewportSize)
        return (anchor, viewportSize, fitScale)
    }

    private func handleMagnify(_ event: NSEvent) -> NSEvent? {
        guard let (anchor, viewportSize, fitScale) = canvasMetricsForEvent(event) else {
            return event
        }
        let current = session.zoomMode.scaleFactor(fitScale: fitScale)
        let target = current * (1.0 + event.magnification)
        session.setZoomAnchored(to: target, anchorViewPoint: anchor, viewportSize: viewportSize, fitScale: fitScale)
        return nil
    }

    private func handleScrollWheel(_ event: NSEvent) -> NSEvent? {
        guard let (anchor, viewportSize, fitScale) = canvasMetricsForEvent(event) else {
            return event
        }
        let mods = event.modifierFlags.intersection([.shift, .command, .option, .control])
        if mods.contains(.shift) || mods.contains(.command) || mods.contains(.option) {
            let rawDelta = abs(event.scrollingDeltaY) >= abs(event.scrollingDeltaX)
                ? event.scrollingDeltaY
                : event.scrollingDeltaX
            guard abs(rawDelta) > 0.001 else { return nil }
            let factorDelta = event.hasPreciseScrollingDeltas ? rawDelta * 0.008 : rawDelta * 0.06
            let current = session.zoomMode.scaleFactor(fitScale: fitScale)
            let target = current * exp(factorDelta)
            session.setZoomAnchored(to: target, anchorViewPoint: anchor, viewportSize: viewportSize, fitScale: fitScale)
            return nil
        }

        if mods.isEmpty && session.zoomMode != .fit {
            session.panOffset = CGSize(
                width: session.panOffset.width + event.scrollingDeltaX,
                height: session.panOffset.height + event.scrollingDeltaY
            )
            return nil
        }
        return event
    }

    private func handleKeyDown(_ event: NSEvent) -> NSEvent? {
        let isEditingText = (editorWindow?.firstResponder is NSTextView) || session.editingTextAnnotationID != nil

        // Escape always commits inline text editing first.
        if event.keyCode == UInt16(kVK_Escape) {
            if session.editingTextAnnotationID != nil {
                session.finishTextEditing()
                editorWindow?.makeFirstResponder(nil)
                return nil
            }
            if session.activeTool == .crop && session.cropRect != nil {
                session.selectTool(.select)
                return nil
            }
            if session.selectedAnnotationID != nil {
                session.selectedAnnotationID = nil
                return nil
            }
            requestClose()
            return nil
        }

        // Let the inline text field receive normal typing, Return, and Delete.
        if isEditingText {
            return event
        }

        let mods = event.modifierFlags.intersection([.command, .shift, .option, .control])
        let chars = (event.charactersIgnoringModifiers ?? "").lowercased()

        if mods == [.command] {
            switch chars {
            case "z":
                session.undo()
                return nil
            case "d":
                session.duplicateSelected()
                return nil
            case "p":
                pinFlattenedToScreen()
                return nil
            case "]":
                session.bringSelectedToFront()
                return nil
            case "[":
                session.sendSelectedToBack()
                return nil
            case "c":
                copyFlattenedToClipboard()
                return nil
            case "s":
                quickSave()
                return nil
            case "=", "+":
                let fit = CanvasCoordinateMapper.fitScale(
                    imageSize: session.imagePixelSize,
                    viewportSize: editorWindow?.contentView?.bounds.size ?? NSSize(width: 900, height: 600)
                )
                session.adjustZoom(by: 0.25, fitScale: fit)
                return nil
            case "-":
                let fit = CanvasCoordinateMapper.fitScale(
                    imageSize: session.imagePixelSize,
                    viewportSize: editorWindow?.contentView?.bounds.size ?? NSSize(width: 900, height: 600)
                )
                session.adjustZoom(by: -0.25, fitScale: fit)
                return nil
            case "0":
                session.resetZoom()
                return nil
            default:
                break
            }
        }

        if mods == [.command, .shift] {
            switch chars {
            case "z":
                session.redo()
                return nil
            case "s":
                saveAsWithPanel()
                return nil
            default:
                break
            }
        }

        if session.selectedAnnotationID != nil,
           mods.isEmpty || mods == [.shift] {
            let step: CGFloat = mods == [.shift] ? 10 : 1
            switch Int(event.keyCode) {
            case kVK_LeftArrow:
                session.nudgeSelected(dx: -step, dy: 0)
                return nil
            case kVK_RightArrow:
                session.nudgeSelected(dx: step, dy: 0)
                return nil
            case kVK_UpArrow:
                session.nudgeSelected(dx: 0, dy: -step)
                return nil
            case kVK_DownArrow:
                session.nudgeSelected(dx: 0, dy: step)
                return nil
            default:
                break
            }
        }

        if mods.isEmpty {
            if event.keyCode == UInt16(kVK_Return) || event.keyCode == UInt16(kVK_ANSI_KeypadEnter) {
                if session.activeTool == .crop && session.cropRect != nil {
                    session.selectTool(.select)
                    return nil
                }
                copyFlattenedToClipboard()
                return nil
            }
            if event.keyCode == UInt16(kVK_Delete) || event.keyCode == UInt16(kVK_ForwardDelete) {
                session.deleteSelected()
                return nil
            }
            if chars == "b" {
                session.updateBeautify { $0.enabled.toggle() }
                return nil
            }
            if let tool = ScreenshotTool.tool(forKeyCharacter: chars) {
                session.selectTool(tool)
                return nil
            }
        }

        return event
    }
}
