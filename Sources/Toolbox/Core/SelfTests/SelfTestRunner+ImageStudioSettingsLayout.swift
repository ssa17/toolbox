import Foundation
import SwiftUI

extension SelfTestRunner {
    /// Image Studio settings page: tab order and deep links, Output and Saving summaries for
    /// every sizing mode and save behavior, the rules that disable dependent controls,
    /// preset values and clamping, and short copy.
    static func testImageStudioSettingsLayout() {
        let module = ModuleRegistry.shared.imageCompressor
        expectEqual(module.id, "image_compressor", "Image Studio settings layout suite must target the Image Studio module")

        expectEqual(ImageStudioSettingsTab.allCases, [.general, .output, .saving], "Tabs must be General, Output, Saving")
        expectEqual(ImageStudioSettingsTab.allCases.map(\.title), ["General", "Output", "Saving"], "Tab titles")
        expectEqual(
            Set(ImageStudioSettingsTab.allCases.map(\.symbolName)).count,
            ImageStudioSettingsTab.allCases.count,
            "Each tab needs its own icon for the icon-only tab bar"
        )
        expectEqual(ImageStudioSettingsTab.tab(focusing: .shortcuts), .general, "Shortcuts link must land on the launch card")
        expectEqual(ImageStudioSettingsTab.tab(focusing: .floatingPill), nil, "Image Studio owns no floating pill")
        expectEqual(
            ToolboxTabbedSettingsPage<ImageStudioSettingsTab, EmptyView, EmptyView>.tab(for: .shortcuts),
            .general,
            "The tabbed page must follow the tab's own focus mapping"
        )

        testImageStudioOutputSummaries()
        testImageStudioSavingSummaries()
        testImageStudioDisabledRules()
        testImageStudioPresets()
        testImageStudioSettingsCopy(module: module)
    }

    private static func testImageStudioOutputSummaries() {
        expectEqual(
            ImageStudioSettingsSummary.output(ImageCompressorConfig()),
            "Same format · 78% · original size",
            "Default Output summary"
        )

        var maxSide = ImageCompressorConfig()
        maxSide.defaultOutputFormat = .jpeg
        maxSide.sizingMode = .maxDimension
        maxSide.maxDimensionPixels = 2048
        expectEqual(ImageStudioSettingsSummary.output(maxSide), "JPEG · 78% · longest side 2048 px", "Longest side summary")

        var scale = ImageCompressorConfig()
        scale.defaultOutputFormat = .heic
        scale.compressionQuality = 0.9
        scale.sizingMode = .percentage
        scale.resizePercent = 50
        expectEqual(ImageStudioSettingsSummary.output(scale), "HEIC · 90% · scale 50%", "Scale summary")

        var exactFit = ImageCompressorConfig()
        exactFit.sizingMode = .exactDimensions
        expectEqual(ImageStudioSettingsSummary.size(exactFit), "fit in 1280 × 720 px", "Exact size with aspect ratio")
        exactFit.exactMaintainAspect = false
        expectEqual(ImageStudioSettingsSummary.size(exactFit), "exactly 1280 × 720 px", "Exact size without aspect ratio")

        var png = ImageCompressorConfig()
        png.defaultOutputFormat = .png
        expectEqual(ImageStudioSettingsSummary.output(png), "PNG · original size", "PNG summary leaves out quality")

        var target = ImageCompressorConfig()
        target.defaultOutputFormat = .avif
        target.sizingMode = .targetSize
        target.targetSizeBytes = 1024 * 1024
        expectEqual(ImageStudioSettingsSummary.output(target), "AVIF · under 1 MB", "File size summary leaves out quality")
        target.targetSizeBytes = ImageCompressorConfig().targetSizeBytes
        expectEqual(ImageStudioSettingsSummary.size(target), "under 500 KB", "Default file size summary")
        target.targetSizeBytes = 1536 * 1024
        expectEqual(ImageStudioSettingsSummary.size(target), "under 1.5 MB", "Fractional MB summary")

        for mode in ImageSizingMode.allCases {
            var cfg = ImageCompressorConfig()
            cfg.sizingMode = mode
            expect(!ImageStudioSettingsSummary.size(cfg).isEmpty, "Size summary for \(mode.rawValue)")
        }
    }

    private static func testImageStudioSavingSummaries() {
        expectEqual(
            ImageStudioSettingsSummary.saving(ImageCompressorConfig()),
            "Next to the original, adds \"-compressed\"",
            "Default Saving summary"
        )
        var clipboard = ImageCompressorConfig()
        clipboard.saveBehavior = .copyToClipboard
        expectEqual(ImageStudioSettingsSummary.saving(clipboard), "Copied to the clipboard", "Clipboard summary")

        var folder = ImageCompressorConfig()
        folder.saveBehavior = .saveToFolder
        folder.defaultSaveDirectory = "~/Pictures"
        expectEqual(ImageStudioSettingsSummary.saving(folder), "Asks for a folder, starting in ~/Pictures", "Folder summary")

        var replace = ImageCompressorConfig()
        replace.saveBehavior = .overwriteOriginals
        expectEqual(ImageStudioSettingsSummary.saving(replace), "Replaces the original, old file to Trash", "Replace summary")
        replace.trashBackupOnOverwrite = false
        expectEqual(ImageStudioSettingsSummary.saving(replace), "Replaces the original, no backup", "Replace without backup")

        var odd = ImageCompressorConfig()
        odd.filenameSuffix = "  "
        expectEqual(ImageStudioSettingsSummary.saving(odd), "Next to the original, adds \"-compressed\"", "Blank suffix shows the cleaned one")

        expectEqual(
            ImageStudioSettingsSummary.fineTuning(ImageCompressorConfig()),
            "Up to 50 images · Subfolders skipped",
            "Default Fine-tuning summary"
        )
        var batch = ImageCompressorConfig()
        batch.maxBatchItems = 25
        batch.recursiveFolderDrop = true
        expectEqual(ImageStudioSettingsSummary.fineTuning(batch), "Up to 25 images · Subfolders included", "Fine-tuning follows edits")

        var shortcut = ImageCompressorConfig()
        expectEqual(ImageStudioSettingsSummary.shortcutStatus(shortcut), "Off. The button still works.", "Shortcut off by default")
        shortcut.enabled = true
        expectEqual(ImageStudioSettingsSummary.shortcutStatus(shortcut), "Opens Image Studio from any app.", "Shortcut on")
        shortcut.shortcut = ShortcutSpec(key: "", modifiers: [])
        expect(ImageStudioSettingsSummary.shortcutStatus(shortcut).hasPrefix("No keys set"), "Empty shortcut status")
    }

    private static func testImageStudioDisabledRules() {
        // Quality: PNG is lossless; File size mode searches the quality itself.
        for format in ImageOutputFormat.allCases {
            var cfg = ImageCompressorConfig()
            cfg.defaultOutputFormat = format
            let disabled = ImageStudioSettingsRules.qualityDisabledReason(cfg) != nil
            expectEqual(disabled, format == .png, "Quality disabled only for PNG (\(format.rawValue))")
        }
        var target = ImageCompressorConfig()
        target.defaultOutputFormat = .jpeg
        target.sizingMode = .targetSize
        expect(ImageStudioSettingsRules.qualityDisabledReason(target) != nil, "Quality disabled in File size mode")

        // JPEG background only when saving as JPEG.
        for format in ImageOutputFormat.allCases {
            var cfg = ImageCompressorConfig()
            cfg.defaultOutputFormat = format
            let applies = ImageStudioSettingsRules.jpegBackgroundDisabledReason(cfg) == nil
            expectEqual(applies, format == .jpeg, "JPEG background applies only to JPEG (\(format.rawValue))")
        }

        // Keep copyright only while metadata is removed.
        var strip = ImageCompressorConfig()
        expectEqual(ImageStudioSettingsRules.keepCopyrightDisabledReason(strip), nil, "Keep copyright applies while stripping")
        strip.stripMetadata = false
        expect(ImageStudioSettingsRules.keepCopyrightDisabledReason(strip) != nil, "Keep copyright disabled while not stripping")
        expectEqual(
            ImageStudioSettingsSummary.keepCopyrightStatus(strip),
            ImageStudioSettingsRules.keepCopyrightDisabledReason(strip),
            "Quick row status explains why it is disabled"
        )

        // Save rows by save behavior.
        let suffixApplies = ImageSaveBehavior.allCases.filter { ImageStudioSettingsRules.suffixDisabledReason($0) == nil }
        expectEqual(suffixApplies, [.saveAlongsideWithSuffix, .saveToFolder, .overwriteOriginals], "Suffix applies to every file mode")
        let folderApplies = ImageSaveBehavior.allCases.filter { ImageStudioSettingsRules.folderDisabledReason($0) == nil }
        expectEqual(folderApplies, [.saveAlongsideWithSuffix, .saveToFolder, .overwriteOriginals], "Folder applies to every file mode")
        let trashApplies = ImageSaveBehavior.allCases.filter { ImageStudioSettingsRules.trashDisabledReason($0) == nil }
        expectEqual(trashApplies, [.overwriteOriginals], "Trash backup applies only to Replace original")
    }

    private static func testImageStudioPresets() {
        expect(
            ImageStudioPresets.qualityPercents.contains(ImageStudioPresets.qualityPercent(ImageCompressorConfig().compressionQuality)),
            "The default quality must be one of the chips"
        )
        var quality = ImageCompressorConfig()
        ImageStudioPresets.setQuality(percent: 5, in: &quality)
        expectEqual(quality.compressionQuality, 0.10, "Quality below the range clamps to 10%")
        ImageStudioPresets.setQuality(percent: 64, in: &quality)
        expectEqual(ImageStudioPresets.qualityPercent(quality.compressionQuality), 64, "Custom quality round-trips")

        expect(ImageStudioPresets.maxDimensionPixels.contains(ImageCompressorConfig().maxDimensionPixels), "Default longest side is a chip")
        expect(ImageStudioPresets.resizePercents.contains(ImageCompressorConfig().resizePercent), "Default scale is a chip")
        expect(ImageStudioPresets.batchLimits.contains(ImageCompressorConfig().maxBatchItems), "Default batch limit is a chip")
        for px in ImageStudioPresets.maxDimensionPixels {
            expectEqual(ImageCompressorConfig.clampedMaxDimension(px), px, "Longest side chip \(px) inside the clamp")
        }
        for pct in ImageStudioPresets.resizePercents {
            expectEqual(ImageCompressorConfig.clampedResizePercent(pct), pct, "Scale chip \(pct) inside the clamp")
        }
        expectEqual(
            ImageStudioPresets.maxDimensionRange,
            ImageCompressorConfig.clampedMaxDimension(0)...ImageCompressorConfig.clampedMaxDimension(.max),
            "Custom longest side range matches the clamp"
        )
        expectEqual(
            ImageStudioPresets.resizePercentRange,
            ImageCompressorConfig.clampedResizePercent(0)...ImageCompressorConfig.clampedResizePercent(.max),
            "Custom scale range matches the clamp"
        )
        expectEqual(
            ImageStudioPresets.exactDimensionRange,
            ImageCompressorConfig.clampedExactDimension(0)...ImageCompressorConfig.clampedExactDimension(.max),
            "Exact size range matches the clamp"
        )
        expectEqual(
            ImageStudioPresets.batchLimitRange,
            ImageCompressorConfig.clampedMaxBatchItems(0)...ImageCompressorConfig.clampedMaxBatchItems(.max),
            "Custom batch limit range matches the clamp"
        )

        // File size chips are in KB; Custom goes through clampedTargetSizeBytes.
        expectEqual(
            ImageStudioPresets.targetSizesKB.map(ImageStudioPresets.sizeLabel(kb:)),
            ["100 KB", "200 KB", "500 KB", "1 MB", "2 MB", "5 MB"],
            "File size chip labels"
        )
        var size = ImageCompressorConfig()
        ImageStudioPresets.setTargetSize(kb: 1, in: &size)
        expectEqual(size.targetSizeBytes, 10 * 1024, "File size below the range clamps to 10 KB")
        ImageStudioPresets.setTargetSize(kb: 500_000, in: &size)
        expectEqual(size.targetSizeBytes, 100 * 1024 * 1024, "File size above the range clamps to 100 MB")
        ImageStudioPresets.setTargetSize(kb: 300, in: &size)
        expectEqual(ImageStudioPresets.targetSizeKB(size.targetSizeBytes), 300, "Custom file size round-trips")
        let kbOptions = ImageStudioPresets.targetSizesKB.map { ToolboxChipOption("\($0)", value: $0) }
        expect(
            !ToolboxChipPicker<Int>.isCustomValue(ImageStudioPresets.targetSizeKB(ImageCompressorConfig().targetSizeBytes), options: kbOptions),
            "The 500 KB default matches a preset chip"
        )
    }

    private static func testImageStudioSettingsCopy(module: ImageCompressorModule) {
        let emDash = "\u{2014}"
        let summaries = [
            ImageStudioSettingsSummary.output(ImageCompressorConfig()),
            ImageStudioSettingsSummary.saving(ImageCompressorConfig()),
            ImageStudioSettingsSummary.fineTuning(ImageCompressorConfig())
        ]
        for text in ImageStudioSettingsCopy.titles + ImageStudioSettingsCopy.subtitles + summaries {
            expect(!text.contains(emDash), "Em dash in Image Studio settings copy: \(text)")
        }
        for subtitle in ImageStudioSettingsCopy.subtitles {
            expect(subtitle.split(separator: " ").count <= 10, "Image Studio subtitle too long: \(subtitle)")
        }
        let allowedCapitals: Set<String> = ["Image", "Studio", "Trash", "JPEG", "PNG", "HEIC", "AVIF"]
        for title in ImageStudioSettingsCopy.titles {
            for word in title.split(separator: " ").dropFirst() {
                guard let first = word.first, first.isUppercase else { continue }
                expect(allowedCapitals.contains(String(word)), "Title not in sentence case: \(title)")
            }
        }
        expect(module.tagline.split(separator: " ").count <= 10, "Image Studio tagline must fit on one line: \(module.tagline)")
        expect(module.aboutSummary.contains("EXIF/GPS stripping"), "About must keep the metadata stripping the tagline dropped")
        expect(module.aboutSummary.contains("crop"), "About must keep the cropping the tagline dropped")
    }
}
