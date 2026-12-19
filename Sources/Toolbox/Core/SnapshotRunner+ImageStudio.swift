import AppKit
import SwiftUI

@MainActor
extension SnapshotRunner {
    /// Image Studio settings page and its batch and crop popovers.
    static func snapshotImageStudio(outURL: URL) {
        let configManager = ConfigManager.shared
        let registry = ModuleRegistry.shared

        // Image Compressor module settings & batch/crop popovers
        let navImageCompressor = NavigationState()
        navImageCompressor.selection = .module("image_compressor")
        navImageCompressor.isSidebarVisible = true
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navImageCompressor),
            size: NSSize(width: 940, height: 1180),
            to: outURL.appendingPathComponent("module_image_compressor.png")
        )
        saveViewSnapshot(
            MainWindowController.makeRootView(navState: navImageCompressor),
            size: NSSize(width: 820, height: 1260),
            to: outURL.appendingPathComponent("module_image_compressor_minwidth.png")
        )

        let imgCompModule = registry.imageCompressor
        imgCompModule.batchRunner.clearSession()
        if let sampleImg = syntheticQuickScreenshotSample(),
           let pngData = ImageEncoding.encodePNG(sampleImg) {
            let uiState = imgCompModule.popoverState
            uiState.syncFromConfig(configManager.config.imageCompressor)
            uiState.outputFormat = .jpeg
            uiState.sizingMode = .percentage
            uiState.resizePercent = 50
            _ = imgCompModule.batchRunner.addPastedImageData(
                pngData,
                suggestedName: "design-mockup.png",
                sourceExtension: "png",
                maxBatchItems: 50,
                options: uiState.currentOptions()
            )
            _ = imgCompModule.batchRunner.addPastedImageData(
                Data(pngData + [0]), // distinct SHA for second synthetic row
                suggestedName: "hero-banner.png",
                sourceExtension: "png",
                maxBatchItems: 50,
                options: uiState.currentOptions()
            )
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.35))
            saveViewSnapshot(
                ImageCompressorPopoverView(
                    module: imgCompModule,
                    uiState: uiState,
                    batchRunner: imgCompModule.batchRunner,
                    onClose: {}
                )
                .background(Color(nsColor: .windowBackgroundColor)),
                size: NSSize(width: 960, height: 640),
                to: outURL.appendingPathComponent("popover_image_compressor_batch.png")
            )

            // Compress-To preset + aggressive warning snapshot
            uiState.sizingMode = .targetSize
            uiState.targetSizeBytes = 100 * 1024
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.35))
            saveViewSnapshot(
                ImageCompressorPopoverView(
                    module: imgCompModule,
                    uiState: uiState,
                    batchRunner: imgCompModule.batchRunner,
                    onClose: {}
                )
                .background(Color(nsColor: .windowBackgroundColor)),
                size: NSSize(width: 960, height: 640),
                to: outURL.appendingPathComponent("popover_image_compressor_compress_to.png")
            )
            uiState.sizingMode = .percentage
            uiState.resizePercent = 50

            if let firstID = imgCompModule.batchRunner.items.first?.id {
                uiState.activeCropItemID = firstID
                saveViewSnapshot(
                    ImageCompressorPopoverView(
                        module: imgCompModule,
                        uiState: uiState,
                        batchRunner: imgCompModule.batchRunner,
                        onClose: {}
                    )
                    .background(Color(nsColor: .windowBackgroundColor)),
                    size: NSSize(width: 960, height: 640),
                    to: outURL.appendingPathComponent("popover_image_compressor_crop.png")
                )
                uiState.activeCropItemID = nil
            }
            uiState.syncFromConfig(configManager.config.imageCompressor)
            imgCompModule.batchRunner.clearSession()
        }
    }
}
