import AppKit
import SwiftUI

@MainActor
extension SnapshotRunner {
    /// Image Studio settings page and its batch and crop popovers.
    static func snapshotImageStudio(outURL: URL) {
        let configManager = ConfigManager.shared
        let registry = ModuleRegistry.shared

        // Settings page: first screen (the acceptance image), the narrowest window, large
        // text, General with Fine-tuning open, each tab, Output in Exact size mode, and the
        // Saving tab with Clipboard (rows that don't apply greyed out).
        let module = registry.imageCompressor
        let prevConfig = configManager.config.imageCompressor
        let prevTextSize = configManager.config.general.textSize
        configManager.config.imageCompressor = ImageCompressorConfig()

        saveFeaturePageSnapshot(moduleID: module.id, file: "module_image_compressor", outURL: outURL)
        saveFeaturePageSnapshot(
            moduleID: module.id,
            file: "module_image_compressor_minwidth",
            outURL: outURL,
            size: NSSize(width: 820, height: 820)
        )
        configManager.config.general.textSize = .large
        saveFeaturePageSnapshot(moduleID: module.id, file: "module_image_compressor_large_text", outURL: outURL)
        configManager.config.general.textSize = prevTextSize

        saveSettingsTabSnapshot(
            ImageCompressorSettingsView(module: module, showFineTuning: true),
            file: "module_image_compressor_fine_tuning",
            outURL: outURL,
            height: 900
        )

        var outputCfg = ImageCompressorConfig()
        outputCfg.defaultOutputFormat = .jpeg
        outputCfg.sizingMode = .maxDimension
        configManager.config.imageCompressor = outputCfg
        saveSettingsTabSnapshot(
            ImageCompressorSettingsView(module: module, initialTab: .output),
            file: "module_image_compressor_output",
            outURL: outURL,
            height: 760
        )

        configManager.config.imageCompressor.defaultOutputFormat = .png
        configManager.config.imageCompressor.sizingMode = .exactDimensions
        saveSettingsTabSnapshot(
            ImageCompressorSettingsView(module: module, initialTab: .output),
            file: "module_image_compressor_output_exact",
            outURL: outURL,
            height: 860
        )
        saveSettingsTabSnapshot(
            ImageCompressorSettingsView(module: module, initialTab: .output),
            file: "module_image_compressor_output_exact_narrow",
            outURL: outURL,
            height: 980,
            width: 600
        )

        configManager.config.imageCompressor.sizingMode = .targetSize
        configManager.config.imageCompressor.defaultOutputFormat = .heic
        saveSettingsTabSnapshot(
            ImageCompressorSettingsView(module: module, initialTab: .output),
            file: "module_image_compressor_output_file_size",
            outURL: outURL,
            height: 760
        )

        configManager.config.imageCompressor = ImageCompressorConfig()
        saveSettingsTabSnapshot(
            ImageCompressorSettingsView(module: module, initialTab: .saving),
            file: "module_image_compressor_saving",
            outURL: outURL,
            height: 760
        )
        configManager.config.imageCompressor.saveBehavior = .copyToClipboard
        configManager.config.imageCompressor.stripMetadata = false
        saveSettingsTabSnapshot(
            ImageCompressorSettingsView(module: module, initialTab: .saving),
            file: "module_image_compressor_saving_clipboard",
            outURL: outURL,
            height: 760
        )
        saveSettingsTabSnapshot(
            ImageCompressorSettingsView(module: module),
            file: "module_image_compressor_general_privacy_off",
            outURL: outURL,
            height: 820,
            width: 600
        )
        configManager.config.imageCompressor = prevConfig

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
