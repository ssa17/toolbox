import AppKit
import CoreGraphics
import Foundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// Activating, key-capable, resizable macOS window for Image Studio so standard window controls
/// (close, minimize, zoom/fullscreen), live resize, sheet pickers, and shortcuts work naturally.
final class ImageCompressorWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func cursorUpdate(with event: NSEvent) {
        if PointerCursorNSView.handleCursorUpdate(in: self) {
            return
        }
        super.cursorUpdate(with: event)
    }
}

typealias ImageCompressorPanel = ImageCompressorWindow

struct ImageCompressorHoverTooltipTarget: Equatable, Sendable {
    let id: String
    let text: String
    let screenRect: CGRect
}

@MainActor
final class ImageCompressorTooltipState {
    private(set) var target: ImageCompressorHoverTooltipTarget?
    var onPresent: ((ImageCompressorHoverTooltipTarget?) -> Void)?
    private var workItem: DispatchWorkItem?
    private var pendingID: String?

    func setTooltip(_ newTarget: ImageCompressorHoverTooltipTarget?, clearingID: String? = nil) {
        if let newTarget {
            workItem?.cancel()
            pendingID = newTarget.id
            if target?.id == newTarget.id {
                if target != newTarget {
                    target = newTarget
                    onPresent?(newTarget)
                }
                return
            }
            if target != nil {
                target = nil
                onPresent?(nil)
            }
            let work = DispatchWorkItem { [weak self] in
                guard let self, self.pendingID == newTarget.id else { return }
                self.target = newTarget
                self.onPresent?(newTarget)
            }
            workItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: work)
        } else if let clearingID {
            if pendingID == clearingID {
                workItem?.cancel()
                workItem = nil
                pendingID = nil
            }
            if target?.id == clearingID {
                target = nil
                onPresent?(nil)
            }
        } else {
            workItem?.cancel()
            workItem = nil
            pendingID = nil
            if target != nil {
                target = nil
                onPresent?(nil)
            }
        }
    }
}

struct ImageCompressorTooltipBubbleView: View {
    let text: String

    var body: some View {
        Text(text)
            .toolboxFont(.caption2.weight(.medium))
            .foregroundStyle(.primary)
            .lineLimit(2)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: 240)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(Color.primary.opacity(0.18), lineWidth: 0.75)
            )
            .shadow(color: .black.opacity(0.24), radius: 5, y: 2)
            .padding(6)
            .toolboxDarkAppearance()
    }
}

@MainActor
final class ImageCompressorPopoverUIState: ObservableObject {
    @Published var outputFormat: ImageOutputFormat = .keepOriginal
    @Published var quality: Double = 0.78
    @Published var sizingMode: ImageSizingMode = .noCap
    @Published var maxDimensionPixels: Int = 2048
    @Published var resizePercent: Int = 50
    @Published var exactWidthPixels: Int = 1280
    @Published var exactHeightPixels: Int = 720
    @Published var exactMaintainAspect: Bool = true
    @Published var allowUpscale: Bool = false
    @Published var targetSizeBytes: Int = 512 * 1024
    @Published var stripMetadata: Bool = true
    @Published var keepIPTCCopyright: Bool = false
    @Published var jpegAlphaBackground: ImageOpaqueBackground = .white
    @Published var saveBehavior: ImageSaveBehavior = .saveAlongsideWithSuffix

    @Published var activeCropItemID: UUID? = nil
    @Published var isDragTargeted: Bool = false
    @Published var isOpeningFilePanel: Bool = false
    @Published var openSequence: Int = 0

    func syncFromConfig(_ config: ImageCompressorConfig) {
        outputFormat = config.defaultOutputFormat
        quality = config.compressionQuality
        sizingMode = config.sizingMode
        maxDimensionPixels = config.maxDimensionPixels
        resizePercent = config.resizePercent
        exactWidthPixels = config.exactWidthPixels
        exactHeightPixels = config.exactHeightPixels
        exactMaintainAspect = config.exactMaintainAspect
        allowUpscale = config.allowUpscale
        targetSizeBytes = config.targetSizeBytes
        stripMetadata = config.stripMetadata
        keepIPTCCopyright = config.keepIPTCCopyright
        jpegAlphaBackground = config.jpegAlphaBackground
        saveBehavior = config.saveBehavior
    }

    func currentOptions(transform: ImageCropTransform = .identity) -> ImageCompressionOptions {
        var opts = ImageCompressionOptions()
        opts.outputFormat = outputFormat
        opts.quality = quality
        opts.sizingMode = sizingMode
        opts.maxDimensionPixels = maxDimensionPixels
        opts.resizePercent = resizePercent
        opts.exactWidthPixels = exactWidthPixels
        opts.exactHeightPixels = exactHeightPixels
        opts.exactMaintainAspect = exactMaintainAspect
        opts.allowUpscale = allowUpscale
        opts.targetSizeBytes = targetSizeBytes
        opts.stripMetadata = stripMetadata
        opts.keepIPTCCopyright = keepIPTCCopyright
        opts.jpegAlphaBackground = jpegAlphaBackground
        opts.transform = transform
        return opts
    }
}

@MainActor
final class ImageCompressorModule: NSObject, ToolboxModule, ObservableObject, NSWindowDelegate {
    let id = "image_compressor"
    let name = "Image Studio"
    let tagline = "Compress, resize, convert, strip photo metadata, and crop images 100% offline with zero permissions."
    let aboutSummary = "Resizable zero-permission Image Studio window for batch compression, resizing (percentage, max side, exact W×H), format conversion, EXIF/GPS stripping, and crop/rotate powered by native ImageIO and CoreImage."
    let featureTips = [
        "Open Image Studio anytime from the Dashboard, menu bar, or optional global shortcut (default ⌃ ⌥ ⌘ I), then drag files, folders, or press ⌘V to paste images.",
        "Resize by Max Side, Scale %, exact W×H pixels, or Target File Size (e.g. ≤ 200 KB) for Slack, GitHub, or uploads.",
        "Click Crop on any row to rotate, flip, crop to aspect presets, and step through Undo (⌘Z) / Redo (⇧⌘Z)."
    ]
    let symbolName = "photo.badge.arrow.down"
    let accentColor = Color.teal
    let category: ModuleCategory = .productivity
    let requiresAccessibility = false
    let supportsEnableToggle = false

    nonisolated static let tempFolderPrefix = "toolbox-imgcomp-"
    private(set) static var lastLaunchSweptCount: Int = 0

    @Published private(set) var config: ImageCompressorConfig = ImageCompressorConfig()
    @Published private(set) var isRunning = false
    @Published private(set) var isPopoverVisible = false

    let hotKeyName = "image_compressor.toggle"
    let engine = ImageProcessingEngine.shared
    let batchRunner = ImageCompressorBatchRunner()
    let popoverState = ImageCompressorPopoverUIState()
    let tooltipState = ImageCompressorTooltipState()

    private var panel: ImageCompressorPanel?
    private var tooltipPanel: NSPanel?
    private var tooltipHostingView: NSHostingView<ImageCompressorTooltipBubbleView>?
    private var localKeyMonitor: Any?
    private var localMouseMonitor: Any?
    private var localScrollMonitor: Any?
    private var hasSyncedPopoverDefaults = false
    private var hasPositionedWindow = false
    private var previousFrontmostApp: NSRunningApplication?
    private var openedFromDashboard = false

    // Crop keyboard nudge handler hooked by ImageCompressorCropView
    var cropNudgeHandler: ((CGFloat, CGFloat) -> Void)?
    var cropApplyHandler: (() -> Void)?

    var liveSessionCacheBytes: Int64 {
        batchRunner.liveCacheByteCount
    }

    override init() {
        super.init()
        popoverState.syncFromConfig(config)
    }

    // MARK: - ToolboxModule

    func isEnabled(in config: ToolboxConfig) -> Bool {
        true
    }

    func setEnabled(_ enabled: Bool, in config: inout ToolboxConfig) {
        config.imageCompressor.enabled = enabled
    }

    func shortcutText(in config: ToolboxConfig) -> String? {
        guard config.imageCompressor.enabled, !config.imageCompressor.shortcut.isEmpty else {
            return nil
        }
        return config.imageCompressor.shortcut.displayString
    }

    func statusText(in config: ToolboxConfig, accessibilityGranted: Bool) -> String {
        if !config.general.appEnabled { return "Paused" }
        if config.imageCompressor.enabled {
            return isRunning ? "Active" : "Standby"
        }
        return "On Demand"
    }

    func start() {
        guard !isRunning else { return }
        registerHotKey()
        isRunning = true
    }

    func stop() {
        HotKeyManager.shared.unregister(name: hotKeyName)
        batchRunner.cancelCurrentRun()
        hidePopover(restoreFocus: false)
        isRunning = false
    }

    func reload(with fullConfig: ToolboxConfig) {
        let wasRunning = isRunning
        let prevShortcut = config.shortcut
        self.config = fullConfig.imageCompressor
        if !hasSyncedPopoverDefaults {
            popoverState.syncFromConfig(fullConfig.imageCompressor)
            hasSyncedPopoverDefaults = true
        }

        guard fullConfig.general.appEnabled else {
            stop()
            return
        }

        if fullConfig.imageCompressor.enabled {
            if !wasRunning {
                start()
            } else if prevShortcut != fullConfig.imageCompressor.shortcut {
                registerHotKey()
            }
        } else if wasRunning {
            HotKeyManager.shared.unregister(name: hotKeyName)
            isRunning = false
        }
    }

    func makeSettingsView() -> AnyView {
        AnyView(ImageCompressorSettingsView(module: self))
    }

    // MARK: - Hotkey & Popover

    private func registerHotKey() {
        HotKeyManager.shared.register(name: hotKeyName, shortcut: config.shortcut) { [weak self] in
            self?.togglePopover()
        }
    }

    func togglePopover() {
        if isPopoverVisible, let win = panel, win.isVisible, !win.isMiniaturized {
            hidePopover()
        } else {
            showPopover()
        }
    }

    func showPopover(returningTo explicitReturnApp: NSRunningApplication? = nil) {
        if !isPopoverVisible {
            let mainWin = MainWindowController.shared.currentWindow
            let frontApp = NSWorkspace.shared.frontmostApplication
            if let explicitReturnApp {
                previousFrontmostApp = explicitReturnApp
                openedFromDashboard = false
            } else if frontApp?.bundleIdentifier != Bundle.main.bundleIdentifier {
                previousFrontmostApp = frontApp
                openedFromDashboard = false
            } else {
                previousFrontmostApp = nil
                openedFromDashboard = (mainWin?.isVisible == true && mainWin?.isKeyWindow == true)
            }
        } else if let explicitReturnApp {
            previousFrontmostApp = explicitReturnApp
            openedFromDashboard = false
        }

        if batchRunner.items.isEmpty {
            popoverState.syncFromConfig(config)
        }
        popoverState.openSequence &+= 1
        tooltipState.setTooltip(nil)

        let defaultWidth: CGFloat = 960
        let defaultHeight: CGFloat = 640
        let win = ensurePanel(width: defaultWidth, height: defaultHeight)

        if !hasPositionedWindow {
            let mouseLocation = NSEvent.mouseLocation
            let screen = NSScreen.screens.first(where: { NSMouseInRect(mouseLocation, $0.frame, false) }) ?? NSScreen.main
            if let vf = screen?.visibleFrame {
                let w = min(defaultWidth, max(700, vf.width - 48))
                let h = min(defaultHeight, max(480, vf.height - 48))
                let frame = NSRect(
                    x: round(vf.midX - w / 2),
                    y: round(vf.midY - h / 2),
                    width: w,
                    height: h
                )
                win.setFrame(frame, display: true)
            } else {
                win.center()
            }
            hasPositionedWindow = true
        } else if let screen = win.screen ?? NSScreen.main {
            let vf = screen.visibleFrame
            var frame = win.frame
            frame.size.width = max(700, min(frame.width, vf.width))
            frame.size.height = max(480, min(frame.height, vf.height))
            frame.origin.x = min(max(frame.origin.x, vf.minX + 12), max(vf.minX + 12, vf.maxX - frame.width - 12))
            frame.origin.y = min(max(frame.origin.y, vf.minY + 12), max(vf.minY + 12, vf.maxY - frame.height - 12))
            if frame != win.frame {
                win.setFrame(frame, display: true)
            }
        }

        if win.isMiniaturized {
            win.deminiaturize(nil)
        }

        tooltipState.onPresent = { [weak self] target in
            self?.updateTooltipPanel(with: target)
        }

        win.makeKeyAndOrderFront(nil)
        if !PermissionsManager.isRunningInDiagnosticMode {
            NSApp.activate()
            if !openedFromDashboard,
               let mainWin = MainWindowController.shared.currentWindow,
               mainWin.isVisible,
               mainWin !== win {
                mainWin.orderBack(nil)
            }
            win.makeKeyAndOrderFront(nil)
        }

        isPopoverVisible = true
        installPopoverMonitors(for: win)
        DispatchQueue.main.async { [weak win] in
            if let win, win.isVisible {
                PointerCursorNSView.syncCursor(in: win)
            }
        }
    }

    internal static func shouldRestoreFocusOnHide(
        wasVisible: Bool,
        openedFromDashboard: Bool,
        restoreFocus: Bool,
        isMainWindowKey: Bool,
        isDiagnosticMode: Bool = PermissionsManager.isRunningInDiagnosticMode
    ) -> Bool {
        !isDiagnosticMode && wasVisible && restoreFocus && !openedFromDashboard && !isMainWindowKey
    }

    private static func restorePreviousAppFocus(returnApp: NSRunningApplication?) {
        if let mainWin = MainWindowController.shared.currentWindow, mainWin.isVisible {
            mainWin.orderBack(nil)
        }
        if let returnApp, !returnApp.isTerminated {
            NSApp.yieldActivation(to: returnApp)
            returnApp.activate()
        } else if ModuleRegistry.shared.quickScreenshot.openEditorCount == 0 {
            NSApp.deactivate()
        }
    }

    func hidePopover(restoreFocus: Bool = true) {
        let wasVisible = isPopoverVisible || (panel?.isVisible ?? false)
        tooltipState.setTooltip(nil)
        tooltipState.onPresent = nil
        hideTooltipPanel()
        removePopoverMonitors()
        batchRunner.cancelCurrentRun()
        panel?.orderOut(nil)
        isPopoverVisible = false
        batchRunner.clearSession()
        popoverState.activeCropItemID = nil

        let returnApp = previousFrontmostApp
        let wasFromDashboard = openedFromDashboard
        previousFrontmostApp = nil
        openedFromDashboard = false

        let isMainWindowKey = MainWindowController.shared.currentWindow?.isKeyWindow ?? false
        if Self.shouldRestoreFocusOnHide(
            wasVisible: wasVisible,
            openedFromDashboard: wasFromDashboard,
            restoreFocus: restoreFocus,
            isMainWindowKey: isMainWindowKey
        ) {
            Self.restorePreviousAppFocus(returnApp: returnApp)
        }
    }

    /// Hand-off entry point (Drop Shelf "Optimize Images" or external URLs).
    func open(with urls: [URL]) {
        guard !urls.isEmpty else { return }
        popoverState.syncFromConfig(config)
        _ = batchRunner.addFileURLs(
            urls,
            maxBatchItems: config.maxBatchItems,
            recursiveFolders: config.recursiveFolderDrop,
            options: popoverState.currentOptions()
        )
        showPopover()
    }

    /// Hand-off entry point from Quick Screenshot editor ("Open in Image Studio").
    func open(with cgImage: CGImage, title: String = "Quick Screenshot", previousFrontmostApp: NSRunningApplication? = nil) {
        guard let pngData = ImageEncoding.encodePNG(cgImage) else { return }
        popoverState.syncFromConfig(config)
        _ = batchRunner.addPastedImageData(
            pngData,
            suggestedName: "\(title).png",
            sourceExtension: "png",
            maxBatchItems: config.maxBatchItems,
            options: popoverState.currentOptions()
        )
        showPopover(returningTo: previousFrontmostApp)
    }

    @discardableResult
    func ensurePanel(width: CGFloat = 960, height: CGFloat = 640) -> ImageCompressorPanel {
        if let panel { return panel }

        let newWindow = ImageCompressorWindow(
            contentRect: NSRect(x: 0, y: 0, width: width, height: height),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        newWindow.level = .normal
        newWindow.acceptsMouseMovedEvents = true
        newWindow.title = "Image Studio"
        newWindow.titleVisibility = .visible
        newWindow.titlebarAppearsTransparent = true
        newWindow.isMovableByWindowBackground = false
        newWindow.minSize = NSSize(width: 700, height: 480)
        newWindow.backgroundColor = NSColor(calibratedRed: 0.11, green: 0.12, blue: 0.15, alpha: 1.0)
        newWindow.hasShadow = true
        newWindow.isReleasedWhenClosed = false
        newWindow.delegate = self
        ToolboxTheme.applyDarkAppearance(to: newWindow)

        let visualEffect = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        visualEffect.appearance = ToolboxTheme.darkAppearance
        visualEffect.material = .windowBackground
        visualEffect.blendingMode = .behindWindow
        visualEffect.state = .active

        let swiftUIView = ImageCompressorPopoverView(
            module: self,
            uiState: popoverState,
            batchRunner: batchRunner,
            onClose: { [weak self] in
                self?.hidePopover()
            }
        )

        let dropHost = ImageCompressorDropHostView(
            rootView: swiftUIView,
            sessionDirectoryProvider: { [weak self] in
                self?.batchRunner.sessionDirectoryURL ?? FileManager.default.temporaryDirectory
            },
            onHoverChanged: { [weak self] hovering in
                self?.popoverState.isDragTargeted = hovering
            },
            onDroppedURLs: { [weak self] urls in
                guard let self else { return }
                let outcome = self.batchRunner.addFileURLs(
                    urls,
                    maxBatchItems: self.config.maxBatchItems,
                    recursiveFolders: self.config.recursiveFolderDrop,
                    options: self.popoverState.currentOptions()
                )
                if outcome.rejectedByCap > 0 && self.config.showToast {
                    HUDToast.shared.show(
                        title: "Batch capped at \(self.config.maxBatchItems) images",
                        symbol: "exclamationmark.triangle",
                        tint: .orange
                    )
                }
            },
            onDroppedImageData: { [weak self] data, name, ext in
                guard let self else { return }
                _ = self.batchRunner.addPastedImageData(
                    data,
                    suggestedName: name,
                    sourceExtension: ext,
                    maxBatchItems: self.config.maxBatchItems,
                    options: self.popoverState.currentOptions()
                )
            }
        )
        dropHost.translatesAutoresizingMaskIntoConstraints = false
        visualEffect.addSubview(dropHost)
        NSLayoutConstraint.activate([
            dropHost.leadingAnchor.constraint(equalTo: visualEffect.leadingAnchor),
            dropHost.trailingAnchor.constraint(equalTo: visualEffect.trailingAnchor),
            dropHost.topAnchor.constraint(equalTo: visualEffect.topAnchor),
            dropHost.bottomAnchor.constraint(equalTo: visualEffect.bottomAnchor)
        ])

        newWindow.contentView = visualEffect
        self.panel = newWindow
        return newWindow
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if sender === panel {
            hidePopover()
            return false
        }
        return true
    }

    func windowDidMiniaturize(_ notification: Notification) {
        guard let win = notification.object as? NSWindow, win === panel else { return }
        let isMainWindowKey = MainWindowController.shared.currentWindow?.isKeyWindow ?? false
        if Self.shouldRestoreFocusOnHide(
            wasVisible: true,
            openedFromDashboard: openedFromDashboard,
            restoreFocus: true,
            isMainWindowKey: isMainWindowKey
        ) {
            Self.restorePreviousAppFocus(returnApp: previousFrontmostApp)
        }
    }

    // MARK: - Paste, Open Panel, & Output Actions

    @discardableResult
    func pasteFromClipboard() -> Bool {
        let pb = NSPasteboard.general

        // 1. Pasted image file URLs
        if let urls = pb.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL], !urls.isEmpty {
            let result = batchRunner.addFileURLs(
                urls,
                maxBatchItems: config.maxBatchItems,
                recursiveFolders: config.recursiveFolderDrop,
                options: popoverState.currentOptions()
            )
            if result.added > 0 {
                return true
            }
        }

        // 2. Raw image bytes matching Clipboard module's accepted types
        let candidates: [(NSPasteboard.PasteboardType, String, String)] = [
            (.png, "Pasted Image.png", "png"),
            (NSPasteboard.PasteboardType(UTType.jpeg.identifier), "Pasted Image.jpg", "jpg"),
            (NSPasteboard.PasteboardType(UTType.heic.identifier), "Pasted Image.heic", "heic"),
            (.tiff, "Pasted Image.tiff", "tiff")
        ]
        for (pbType, defaultName, ext) in candidates {
            if let data = pb.data(forType: pbType), !data.isEmpty {
                return batchRunner.addPastedImageData(
                    data,
                    suggestedName: defaultName,
                    sourceExtension: ext,
                    maxBatchItems: config.maxBatchItems,
                    options: popoverState.currentOptions()
                )
            }
        }

        if config.showToast {
            HUDToast.shared.show(
                title: "No image found on clipboard",
                symbol: "doc.on.clipboard",
                tint: .orange
            )
        }
        return false
    }

    private func presentFilePanel<P: NSSavePanel>(
        _ filePanel: P,
        completion: @escaping @MainActor (NSApplication.ModalResponse) -> Void
    ) {
        popoverState.isOpeningFilePanel = true
        if let win = panel, win.isVisible {
            filePanel.beginSheetModal(for: win) { [weak self] response in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.popoverState.isOpeningFilePanel = false
                    completion(response)
                }
            }
        } else {
            filePanel.begin { [weak self] response in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.popoverState.isOpeningFilePanel = false
                    completion(response)
                }
            }
        }
    }

    func chooseFilesWithOpenPanel() {
        let openPanel = NSOpenPanel()
        openPanel.allowsMultipleSelection = true
        openPanel.canChooseFiles = true
        openPanel.canChooseDirectories = true
        openPanel.allowedContentTypes = [.image, .folder]
        openPanel.prompt = "Add to Studio"

        presentFilePanel(openPanel) { [weak self] response in
            guard let self, response == .OK, !openPanel.urls.isEmpty else { return }
            _ = self.batchRunner.addFileURLs(
                openPanel.urls,
                maxBatchItems: self.config.maxBatchItems,
                recursiveFolders: self.config.recursiveFolderDrop,
                options: self.popoverState.currentOptions()
            )
        }
    }

    func applyBatchWithCurrentOptions() {
        guard !batchRunner.items.isEmpty else { return }

        if popoverState.saveBehavior == .saveToFolder {
            let folderPanel = NSOpenPanel()
            folderPanel.canChooseFiles = false
            folderPanel.canChooseDirectories = true
            folderPanel.canCreateDirectories = true
            folderPanel.allowsMultipleSelection = false
            folderPanel.prompt = "Save Here"
            let expanded = (config.defaultSaveDirectory as NSString).expandingTildeInPath
            folderPanel.directoryURL = URL(fileURLWithPath: expanded, isDirectory: true)

            presentFilePanel(folderPanel) { [weak self] response in
                guard let self, response == .OK, let folderURL = folderPanel.url else { return }
                Task { @MainActor [weak self] in
                    await self?.executeBatchApply(explicitFolder: folderURL)
                }
            }
            return
        }

        Task { @MainActor [weak self] in
            await self?.executeBatchApply(explicitFolder: nil)
        }
    }

    private func executeBatchApply(explicitFolder: URL?) async {
        let summary = await batchRunner.applyAll(
            options: popoverState.currentOptions(),
            saveBehavior: popoverState.saveBehavior,
            filenameSuffix: config.filenameSuffix,
            saveDirectoryPath: config.defaultSaveDirectory,
            trashBackupOnOverwrite: config.trashBackupOnOverwrite,
            explicitTargetFolder: explicitFolder
        )

        DeveloperEventLog.shared.record(
            .imageCompressor,
            "Processed \(summary.processedCount) image(s)",
            detail: "\(Self.formatBytes(summary.totalBeforeBytes)) → \(Self.formatBytes(summary.totalAfterBytes)), errors: \(summary.errorCount)"
        )

        if config.showToast && summary.processedCount > 0 {
            let beforeStr = Self.formatBytes(summary.totalBeforeBytes)
            let afterStr = Self.formatBytes(summary.totalAfterBytes)
            let pct = summary.totalBeforeBytes > 0
                ? Int(((Double(summary.totalBeforeBytes - summary.totalAfterBytes) / Double(summary.totalBeforeBytes)) * 100.0).rounded())
                : 0
            let actionWord = summary.copiedCount > 0 ? "Copied" : "Saved"
            let pctText = pct > 0 ? " (-\(pct)%)" : ""
            HUDToast.shared.show(
                title: "\(actionWord) \(summary.processedCount) image(s): \(beforeStr) → \(afterStr)\(pctText)",
                symbol: "photo.badge.arrow.down",
                tint: .teal
            )
        }

        if summary.errorCount == 0 && summary.cancelledCount == 0 && summary.processedCount > 0 {
            if config.closeAfterApply {
                hidePopover()
            }
        }
    }

    @discardableResult
    func copyItemToClipboard(id: UUID) -> Bool {
        guard let item = batchRunner.item(withID: id) else { return false }
        let opts = popoverState.currentOptions(transform: item.transform)
        if let data = try? item.loadInputData(),
           case .success(let processed) = engine.process(data: data, sourceExtension: item.sourceExtension, options: opts) {
            let ok = ImageOutputFileOps.copyToPasteboard(result: processed)
            if ok && config.showToast {
                HUDToast.shared.show(
                    title: Self.compressedToastSummary(result: processed, action: "Copied"),
                    symbol: "doc.on.clipboard.fill",
                    tint: .teal
                )
            }
            return ok
        }
        return false
    }

    func saveItemToFolder(id: UUID) {
        guard let item = batchRunner.item(withID: id),
              let data = try? item.loadInputData() else { return }
        let opts = popoverState.currentOptions(transform: item.transform)
        guard case .success(let processed) = engine.process(
            data: data,
            sourceExtension: item.sourceExtension,
            options: opts
        ) else {
            return
        }

        let savePanel = NSSavePanel()
        savePanel.canCreateDirectories = true
        if let uti = UTType(processed.outputUTI) {
            savePanel.allowedContentTypes = [uti]
        }
        let stem = ImageEncoding.sanitizeFilenameStem((item.displayName as NSString).deletingPathExtension)
        let suffix = ImageCompressorConfig.sanitizedSuffix(config.filenameSuffix)
        savePanel.nameFieldStringValue = "\(stem)\(suffix).\(processed.outputExtension)"
        let expanded = (config.defaultSaveDirectory as NSString).expandingTildeInPath
        savePanel.directoryURL = URL(fileURLWithPath: expanded, isDirectory: true)

        presentFilePanel(savePanel) { [weak self] response in
            guard let self, response == .OK, let destURL = savePanel.url else { return }
            do {
                try processed.outputData.write(to: destURL, options: .atomic)
                if self.config.showToast {
                    HUDToast.shared.show(
                        title: Self.compressedToastSummary(result: processed, action: "Saved \(destURL.lastPathComponent)"),
                        symbol: "checkmark.circle.fill",
                        tint: .teal
                    )
                }
            } catch {
                HUDToast.shared.show(
                    title: "Save failed: \(error.localizedDescription)",
                    symbol: "exclamationmark.triangle.fill",
                    tint: .orange
                )
            }
        }
    }

    // MARK: - Hand-off APIs (Quick Screenshot & Clipboard Image History)

    // MARK: - Smart Compress (best-practice auto reduction)

    /// A smart-compress candidate: the chosen encoded result plus a human-readable note
    /// describing the method and quality trade-off. `didWin` is false when no lossy encode
    /// meaningfully beats the lossless baseline (the image is "already optimized").
    struct SmartCompressChoice {
        let result: ImageProcessingResult
        let note: String
        let didWin: Bool
    }

    /// Chooses the best best-practice reduction for a `CGImage`. The decision (and the win
    /// threshold) lives in `ImageProcessingEngine.smartEstimate` so the live preview and the
    /// executed action always agree; this method re-encodes the winning format to obtain the
    /// concrete `ImageProcessingResult` used for copy/save. Falls back to the lossless baseline
    /// when nothing beats it, in which case `didWin` is false.
    private func chooseSmartChoice(
        cgImage: CGImage,
        reuseEstimate: ImageProcessingEngine.SmartEstimate? = nil
    ) -> SmartCompressChoice? {
        // When the live editor already produced a current estimate off-main, reuse it so the
        // executed action only re-encodes the winning format instead of re-running the triple
        // estimate on the main thread.
        let estimate = reuseEstimate ?? engine.smartEstimate(
            cgImage: cgImage,
            jpegAlphaBackground: config.jpegAlphaBackground
        )
        guard let estimate else { return nil }

        if estimate.wouldReduce {
            let format: ImageOutputFormat = estimate.formatLabel == "HEIC" ? .heic : .jpeg
            var opts = ImageCompressionOptions(config: config)
            opts.outputFormat = format
            opts.quality = ImageProcessingEngine.smartQuality
            opts.sizingMode = .noCap
            if case .success(let res) = engine.process(cgImage: cgImage, options: opts), !res.reusedOriginalBytes {
                let qLabel = "q\(Int((ImageProcessingEngine.smartQuality * 100).rounded()))"
                let note = "Smart compress → \(estimate.formatLabel) \(qLabel) · \(Self.formatBytes(res.originalByteCount)) → \(Self.formatBytes(res.outputByteCount)) · text may soften slightly"
                return SmartCompressChoice(result: res, note: note, didWin: true)
            }
        }

        // No meaningful win: keep the lossless baseline and report "already optimized".
        guard let baseline = ImageEncoding.encodePNG(cgImage) else { return nil }
        let baselineCount = baseline.count
        let size = CGSize(width: cgImage.width, height: cgImage.height)
        let baselineResult = ImageProcessingResult(
            outputData: baseline,
            originalByteCount: baselineCount,
            outputByteCount: baselineCount,
            outputUTI: UTType.png.identifier,
            outputExtension: "png",
            detectedSourceUTI: UTType.png.identifier,
            sourcePixelSize: size,
            outputPixelSize: size,
            badges: [.alreadyOptimized],
            reusedOriginalBytes: true,
            targetSizeMet: true,
            usedQuality: nil
        )
        return SmartCompressChoice(
            result: baselineResult,
            note: "Already optimized · \(Self.formatBytes(baselineCount))",
            didWin: false
        )
    }

    /// Smart-compresses a `CGImage` and copies the best result to the clipboard, notifying the
    /// user of the method and trade-off. Returns whether the copy succeeded and whether a real
    /// reduction happened (so callers can decide whether to auto-close).
    @discardableResult
    func smartCompressAndCopy(
        cgImage: CGImage,
        sourceLabel: String = "Screenshot",
        reuseEstimate: ImageProcessingEngine.SmartEstimate? = nil
    ) -> (copied: Bool, didWin: Bool) {
        guard let choice = chooseSmartChoice(cgImage: cgImage, reuseEstimate: reuseEstimate) else { return (false, false) }
        let copied = ImageOutputFileOps.copyToPasteboard(result: choice.result)
        guard copied else { return (false, choice.didWin) }
        DeveloperEventLog.shared.record(
            .imageCompressor,
            "Smart-compressed & copied \(sourceLabel)",
            detail: choice.note
        )
        if config.showToast {
            HUDToast.shared.show(
                title: choice.note,
                symbol: choice.didWin ? "photo.badge.arrow.down" : "checkmark.seal.fill",
                tint: choice.didWin ? .teal : .green
            )
        }
        return (true, choice.didWin)
    }

    /// Smart-compresses a `CGImage` and saves the best result into `directoryPath`, notifying the
    /// user of the method and trade-off.
    func smartCompressAndSave(
        cgImage: CGImage,
        directoryPath: String,
        filenameStem: String,
        reuseEstimate: ImageProcessingEngine.SmartEstimate? = nil
    ) -> Result<(URL, ImageProcessingResult), Error> {
        guard let choice = chooseSmartChoice(cgImage: cgImage, reuseEstimate: reuseEstimate) else {
            return .failure(ImageProcessingError.encodeFailed("Could not prepare compressed image"))
        }
        let expanded = (directoryPath as NSString).expandingTildeInPath
        let dirURL = URL(fileURLWithPath: expanded, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
            let destURL = ImageOutputFileOps.resolveSaveToFolderURL(
                folderURL: dirURL,
                originalStem: filenameStem,
                suffix: config.filenameSuffix,
                outputExtension: choice.result.outputExtension
            )
            try choice.result.outputData.write(to: destURL, options: .atomic)
            DeveloperEventLog.shared.record(
                .imageCompressor,
                "Smart-compressed & saved \(destURL.lastPathComponent)",
                detail: choice.note
            )
            if config.showToast {
                HUDToast.shared.show(
                    title: choice.note,
                    symbol: choice.didWin ? "photo.badge.arrow.down" : "checkmark.seal.fill",
                    tint: choice.didWin ? .teal : .green
                )
            }
            return .success((destURL, choice.result))
        } catch {
            return .failure(error)
        }
    }

    /// Compresses an in-memory `CGImage` using `config` defaults and copies it to the clipboard.
    @discardableResult
    func compressAndCopy(cgImage: CGImage, sourceLabel: String = "Screenshot") -> ImageProcessingResult? {
        let options = ImageCompressionOptions(config: config)
        switch engine.process(cgImage: cgImage, options: options) {
        case .success(let result):
            let copied = ImageOutputFileOps.copyToPasteboard(result: result)
            guard copied else { return nil }
            DeveloperEventLog.shared.record(
                .imageCompressor,
                "Compressed & copied \(sourceLabel)",
                detail: "\(Self.formatBytes(result.originalByteCount)) → \(Self.formatBytes(result.outputByteCount))"
            )
            if config.showToast {
                HUDToast.shared.show(
                    title: Self.compressedToastSummary(result: result, action: "copy"),
                    symbol: "photo.badge.arrow.down",
                    tint: .teal
                )
            }
            return result
        case .failure(let err):
            if config.showToast {
                HUDToast.shared.show(
                    title: "Compression failed: \(err.localizedDescription)",
                    symbol: "exclamationmark.triangle.fill",
                    tint: .orange
                )
            }
            return nil
        }
    }

    /// Compresses an in-memory `CGImage` using `config` defaults and saves it into `directoryPath`.
    func compressAndSave(
        cgImage: CGImage,
        directoryPath: String,
        filenameStem: String
    ) -> Result<(URL, ImageProcessingResult), Error> {
        let options = ImageCompressionOptions(config: config)
        switch engine.process(cgImage: cgImage, options: options) {
        case .success(let result):
            let expanded = (directoryPath as NSString).expandingTildeInPath
            let dirURL = URL(fileURLWithPath: expanded, isDirectory: true)
            do {
                try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
                let destURL = ImageOutputFileOps.resolveSaveToFolderURL(
                    folderURL: dirURL,
                    originalStem: filenameStem,
                    suffix: config.filenameSuffix,
                    outputExtension: result.outputExtension
                )
                try result.outputData.write(to: destURL, options: .atomic)
                DeveloperEventLog.shared.record(
                    .imageCompressor,
                    "Compressed & saved \(destURL.lastPathComponent)",
                    detail: "\(Self.formatBytes(result.originalByteCount)) → \(Self.formatBytes(result.outputByteCount))"
                )
                if config.showToast {
                    HUDToast.shared.show(
                        title: Self.compressedToastSummary(result: result, action: destURL.lastPathComponent),
                        symbol: "photo.badge.arrow.down",
                        tint: .teal
                    )
                }
                return .success((destURL, result))
            } catch {
                return .failure(error)
            }
        case .failure(let err):
            return .failure(err)
        }
    }

    /// Compresses a file on disk (used by Clipboard Image History's `Compress & Copy`) and copies to clipboard.
    @discardableResult
    func compressAndCopy(fileURL: URL) -> ImageProcessingResult? {
        guard let data = try? Data(contentsOf: fileURL) else {
            HUDToast.shared.show(title: "Image file is missing", symbol: "exclamationmark.triangle", tint: .orange)
            return nil
        }
        let options = ImageCompressionOptions(config: config)
        let ext = fileURL.pathExtension.isEmpty ? nil : fileURL.pathExtension
        switch engine.process(data: data, sourceExtension: ext, options: options) {
        case .success(let result):
            let copied = ImageOutputFileOps.copyToPasteboard(result: result)
            guard copied else { return nil }
            DeveloperEventLog.shared.record(
                .imageCompressor,
                "Compressed & copied clipboard image",
                detail: "\(Self.formatBytes(result.originalByteCount)) → \(Self.formatBytes(result.outputByteCount))"
            )
            if config.showToast {
                HUDToast.shared.show(
                    title: Self.compressedToastSummary(result: result, action: "copy"),
                    symbol: "photo.badge.arrow.down",
                    tint: .teal
                )
            }
            return result
        case .failure(let err):
            if config.showToast {
                HUDToast.shared.show(
                    title: "Compression failed: \(err.localizedDescription)",
                    symbol: "exclamationmark.triangle.fill",
                    tint: .orange
                )
            }
            return nil
        }
    }

    // MARK: - Temp Sweep

    @discardableResult
    static func sweepStaleTempFiles(excluding activeSessionDirName: String? = nil) -> Int {
        let fm = FileManager.default
        let tempDir = fm.temporaryDirectory
        guard let entries = try? fm.contentsOfDirectory(
            at: tempDir,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else {
            return 0
        }
        var swept = 0
        for entry in entries where entry.lastPathComponent.hasPrefix(tempFolderPrefix) {
            if let activeSessionDirName, entry.lastPathComponent == activeSessionDirName {
                continue
            }
            if (try? fm.removeItem(at: entry)) != nil {
                swept += 1
            }
        }
        lastLaunchSweptCount = swept
        return swept
    }

    // MARK: - Tooltip Panel & Local Monitors

    func updateTooltipPanel(with target: ImageCompressorHoverTooltipTarget?, requireMouseInside: Bool = true) {
        guard let parentPanel = panel, parentPanel.isVisible, let target else {
            hideTooltipPanel()
            return
        }
        if requireMouseInside && !parentPanel.frame.contains(NSEvent.mouseLocation) {
            tooltipState.setTooltip(nil)
            return
        }

        let bubbleView = ImageCompressorTooltipBubbleView(text: target.text)
        let tipPanel: NSPanel
        let hosting: NSHostingView<ImageCompressorTooltipBubbleView>

        if let existing = tooltipPanel, let existingHosting = tooltipHostingView {
            existingHosting.rootView = bubbleView
            tipPanel = existing
            hosting = existingHosting
        } else {
            let newTip = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: 220, height: 38),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            newTip.isFloatingPanel = true
            newTip.level = NSWindow.Level(rawValue: parentPanel.level.rawValue + 1)
            newTip.isOpaque = false
            newTip.backgroundColor = .clear
            newTip.hasShadow = false
            newTip.hidesOnDeactivate = false
            newTip.ignoresMouseEvents = true
            newTip.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
            ToolboxTheme.applyDarkAppearance(to: newTip)

            let newHost = NSHostingView(rootView: bubbleView)
            newTip.contentView = newHost
            tooltipPanel = newTip
            tooltipHostingView = newHost
            tipPanel = newTip
            hosting = newHost
        }

        hosting.layoutSubtreeIfNeeded()
        let rawSize = hosting.fittingSize
        let size = NSSize(width: min(max(rawSize.width, 60), 264), height: min(max(rawSize.height, 28), 72))

        let shadowInset: CGFloat = 6
        let parentFrame = parentPanel.frame
        let minX = parentFrame.minX + 8 - shadowInset
        let maxX = max(minX, parentFrame.maxX - 8 + shadowInset - size.width)
        var originX = min(max(target.screenRect.midX - size.width / 2, minX), maxX)
        let belowOriginY = target.screenRect.minY - 4 + shadowInset - size.height
        let aboveOriginY = target.screenRect.maxY + 4 - shadowInset
        var originY = belowOriginY
        if belowOriginY + shadowInset < parentFrame.minY + 6,
           aboveOriginY + size.height - shadowInset <= parentFrame.maxY - 6 {
            originY = aboveOriginY
        }

        if let visible = parentPanel.screen?.visibleFrame {
            originX = min(max(originX, visible.minX + 4), max(visible.minX + 4, visible.maxX - size.width - 4))
            originY = min(max(originY, visible.minY + 4), max(visible.minY + 4, visible.maxY - size.height - 4))
        }

        tipPanel.setFrame(NSRect(x: originX, y: originY, width: size.width, height: size.height), display: true)
        if tipPanel.parent !== parentPanel {
            parentPanel.addChildWindow(tipPanel, ordered: .above)
        }
        tipPanel.orderFrontRegardless()
    }

    private func hideTooltipPanel() {
        guard let tipPanel = tooltipPanel else { return }
        tipPanel.parent?.removeChildWindow(tipPanel)
        tipPanel.orderOut(nil)
    }

    private func installPopoverMonitors(for panel: ImageCompressorPanel) {
        removePopoverMonitors()

        localMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self, weak panel] event in
            guard let self, let panel, panel.isVisible else { return event }
            if event.window === panel && event.type == .leftMouseDown {
                self.tooltipState.setTooltip(nil)
            }
            return event
        }

        localScrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self, weak panel] event in
            guard let self, let panel, panel.isVisible, event.window === panel else { return event }
            self.tooltipState.setTooltip(nil)
            return event
        }

        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self, weak panel] event in
            guard let self,
                  let panel,
                  panel.isVisible,
                  panel.attachedSheet == nil,
                  NSApp.keyWindow === panel || event.window === panel else {
                return event
            }

            let isEditingText = panel.firstResponder is NSTextView
            let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])

            if event.keyCode == 53 { // Esc
                if isEditingText {
                    panel.makeFirstResponder(nil)
                    return nil
                }
                if self.popoverState.activeCropItemID != nil {
                    self.popoverState.activeCropItemID = nil
                } else {
                    self.hidePopover()
                }
                return nil
            }

            if isEditingText {
                return event
            }

            if mods == [.command], let chars = event.charactersIgnoringModifiers?.lowercased() {
                switch chars {
                case "w":
                    self.hidePopover()
                    return nil
                case "v":
                    _ = self.pasteFromClipboard()
                    return nil
                case "c":
                    if let cropID = self.popoverState.activeCropItemID {
                        _ = self.copyItemToClipboard(id: cropID)
                        return nil
                    } else if let firstID = self.batchRunner.items.first?.id {
                        _ = self.copyItemToClipboard(id: firstID)
                        return nil
                    }
                case "s":
                    if let cropID = self.popoverState.activeCropItemID {
                        self.saveItemToFolder(id: cropID)
                        return nil
                    } else if !self.batchRunner.items.isEmpty {
                        self.applyBatchWithCurrentOptions()
                        return nil
                    }
                case "z":
                    if let cropID = self.popoverState.activeCropItemID {
                        self.batchRunner.undoTransform(for: cropID, options: self.popoverState.currentOptions())
                        return nil
                    }
                case "0":
                    if let cropID = self.popoverState.activeCropItemID {
                        self.batchRunner.resetTransform(for: cropID, options: self.popoverState.currentOptions())
                        return nil
                    }
                default:
                    break
                }
            }

            if mods == [.command, .shift],
               event.charactersIgnoringModifiers?.lowercased() == "z",
               let cropID = self.popoverState.activeCropItemID {
                self.batchRunner.redoTransform(for: cropID, options: self.popoverState.currentOptions())
                return nil
            }

            if self.popoverState.activeCropItemID != nil {
                switch event.keyCode {
                case 36, 76: // Return
                    self.cropApplyHandler?()
                    return nil
                case 123: // Left
                    self.cropNudgeHandler?(mods.contains(.shift) ? -10 : -1, 0)
                    return nil
                case 124: // Right
                    self.cropNudgeHandler?(mods.contains(.shift) ? 10 : 1, 0)
                    return nil
                case 125: // Down
                    self.cropNudgeHandler?(0, mods.contains(.shift) ? 10 : 1)
                    return nil
                case 126: // Up
                    self.cropNudgeHandler?(0, mods.contains(.shift) ? -10 : -1)
                    return nil
                default:
                    break
                }
            }

            return event
        }
    }

    private func removePopoverMonitors() {
        if let localMouseMonitor {
            NSEvent.removeMonitor(localMouseMonitor)
            self.localMouseMonitor = nil
        }
        if let localScrollMonitor {
            NSEvent.removeMonitor(localScrollMonitor)
            self.localScrollMonitor = nil
        }
        if let localKeyMonitor {
            NSEvent.removeMonitor(localKeyMonitor)
            self.localKeyMonitor = nil
        }
    }

    // MARK: - Formatting

    static func formatBytes(_ bytes: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(max(0, bytes)), countStyle: .file)
    }

    static func compressedToastSummary(result: ImageProcessingResult, action: String) -> String {
        let before = formatBytes(result.originalByteCount)
        let after = formatBytes(result.outputByteCount)
        if result.reusedOriginalBytes {
            return "Already optimized (\(after)) · \(action)"
        }
        return "Compressed \(before) → \(after) · \(action)"
    }
}
