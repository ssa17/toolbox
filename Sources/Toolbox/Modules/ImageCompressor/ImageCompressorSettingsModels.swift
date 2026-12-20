import Foundation

/// Image Studio settings tabs: the launch card and overview cards first, then the output
/// defaults (format, quality, size) and where exported images are saved.
enum ImageStudioSettingsTab: String, ToolboxSettingsTab {
    case general = "general"
    case output = "output"
    case saving = "saving"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: return "General"
        case .output: return "Output"
        case .saving: return "Saving"
        }
    }

    var symbolName: String {
        switch self {
        case .general: return "gearshape"
        case .output: return "photo"
        case .saving: return "square.and.arrow.down"
        }
    }

    /// The shortcut lives in the launch card on General. Image Studio has no floating pill.
    static func tab(focusing anchor: ModuleFocusAnchor) -> ImageStudioSettingsTab? {
        switch anchor {
        case .shortcuts: return .general
        case .floatingPill: return nil
        }
    }
}

// MARK: - Page-local names

/// Short names and one-line captions for the output formats (the config's own labels
/// are kept for the studio window).
extension ImageOutputFormat {
    var settingsTitle: String {
        switch self {
        case .keepOriginal: return "Keep original"
        case .jpeg, .png, .heic, .avif: return label
        }
    }

    var settingsCaption: String {
        switch self {
        case .keepOriginal: return "Keeps each file's format. WebP saves as JPEG or PNG."
        case .jpeg: return "Small photos everywhere. No transparency."
        case .png: return "Lossless. Best for screenshots and transparency."
        case .heic: return "Smaller than JPEG and keeps transparency."
        case .avif: return "Smallest files. Some older apps can't open them."
        }
    }

    /// Format part of the Output card summary.
    var summaryTitle: String {
        self == .keepOriginal ? "Same format" : label
    }
}

extension ImageSizingMode {
    var settingsTitle: String {
        switch self {
        case .noCap: return "Original"
        case .maxDimension: return "Longest side"
        case .percentage: return "Scale"
        case .exactDimensions: return "Exact size"
        case .targetSize: return "File size"
        }
    }

    var settingsExplanation: String {
        switch self {
        case .noCap: return "Keeps every image at its own pixel size."
        case .maxDimension: return "Shrinks large images so their longest side fits."
        case .percentage: return "Scales width and height by the same amount."
        case .exactDimensions: return "Resizes to a width and height you pick."
        case .targetSize: return "Picks the quality, then fewer pixels if needed."
        }
    }
}

extension ImageSaveBehavior {
    var settingsTitle: String {
        switch self {
        case .saveAlongsideWithSuffix: return "Next to original"
        case .copyToClipboard: return "Clipboard"
        case .saveToFolder: return "Folder"
        case .overwriteOriginals: return "Replace original"
        }
    }

    var settingsSymbol: String {
        switch self {
        case .saveAlongsideWithSuffix: return "doc.on.doc"
        case .copyToClipboard: return "doc.on.clipboard"
        case .saveToFolder: return "folder"
        case .overwriteOriginals: return "arrow.triangle.2.circlepath"
        }
    }

    var settingsExplanation: String {
        switch self {
        case .saveAlongsideWithSuffix: return "Saves a copy in the original's folder."
        case .copyToClipboard: return "Copies the result, ready to paste."
        case .saveToFolder: return "Asks for a folder each time you export."
        case .overwriteOriginals: return "Replaces the file. A new format saves alongside."
        }
    }
}

// MARK: - Presets

/// Chip values and Custom ranges, matching the config's clamps.
enum ImageStudioPresets {
    static let qualityPercents = [60, 78, 90, 100]
    static let qualityRange = 10...100

    static let maxDimensionPixels = [2048, 1600, 1280, 800]
    static let maxDimensionRange = 64...16384

    static let resizePercents = [75, 50, 25]
    static let resizePercentRange = 10...100

    static let targetSizesKB = [100, 200, 500, 1024, 2048, 5120]
    static let targetSizeRangeKB = 10...(100 * 1024)

    static let exactDimensionRange = 16...16384

    static let batchLimits = [25, 50, 100]
    static let batchLimitRange = 5...100

    /// "78%".
    static func qualityPercent(_ quality: Double) -> Int {
        Int((ImageCompressorConfig.clampedQuality(quality) * 100).rounded())
    }

    static func setQuality(percent: Int, in config: inout ImageCompressorConfig) {
        config.compressionQuality = ImageCompressorConfig.clampedQuality(Double(percent) / 100)
    }

    static func targetSizeKB(_ bytes: Int) -> Int {
        ImageCompressorConfig.clampedTargetSizeBytes(bytes) / 1024
    }

    static func setTargetSize(kb: Int, in config: inout ImageCompressorConfig) {
        config.targetSizeBytes = ImageCompressorConfig.clampedTargetSizeBytes(kb * 1024)
    }

    /// "100 KB", "1 MB", "1.5 MB".
    static func sizeLabel(kb: Int) -> String {
        guard kb >= 1024 else { return "\(kb) KB" }
        if kb % 1024 == 0 { return "\(kb / 1024) MB" }
        var text = String(format: "%.1f", Double(kb) / 1024)
        if text.hasSuffix(".0") { text.removeLast(2) }
        return "\(text) MB"
    }
}

// MARK: - When a setting applies

/// Which dependent settings apply, from the export code: quality only matters for lossy
/// output outside File size mode, the JPEG fill only when saving as JPEG, the copyright
/// exception only while metadata is removed, and the save rows by save behavior.
/// A nil reason means the setting applies; otherwise it is the disabled control's tooltip.
enum ImageStudioSettingsRules {
    /// PNG is lossless, and File size mode searches the quality itself.
    static func qualityDisabledReason(_ cfg: ImageCompressorConfig) -> String? {
        if cfg.defaultOutputFormat == .png { return "PNG is lossless, so quality doesn't apply." }
        if cfg.sizingMode == .targetSize { return "File size mode picks the quality for you." }
        return nil
    }

    /// Only JPEG output is flattened; other formats keep (or fall back to PNG for) transparency.
    static func jpegBackgroundDisabledReason(_ cfg: ImageCompressorConfig) -> String? {
        cfg.defaultOutputFormat == .jpeg ? nil : "Only used when saving as JPEG."
    }

    static func keepCopyrightDisabledReason(_ cfg: ImageCompressorConfig) -> String? {
        cfg.stripMetadata ? nil : "All photo info is kept while removal is off."
    }

    /// Clipboard copies are never written as files. Replace uses the suffix when the
    /// format changes or the image was pasted.
    static func suffixDisabledReason(_ behavior: ImageSaveBehavior) -> String? {
        behavior == .copyToClipboard ? "Clipboard copies have no file name." : nil
    }

    /// Folder mode starts its folder picker here; the other file modes save pasted images here.
    static func folderDisabledReason(_ behavior: ImageSaveBehavior) -> String? {
        behavior == .copyToClipboard ? "Clipboard copies aren't saved to a folder." : nil
    }

    static func trashDisabledReason(_ behavior: ImageSaveBehavior) -> String? {
        behavior == .overwriteOriginals ? nil : "Only used when replacing originals."
    }

    static func suffixSubtitle(_ behavior: ImageSaveBehavior) -> String {
        switch behavior {
        case .overwriteOriginals: return "Used only when the format changes."
        case .copyToClipboard: return "Not used for clipboard copies."
        case .saveAlongsideWithSuffix, .saveToFolder: return "Added before the file extension."
        }
    }

    static func folderSubtitle(_ behavior: ImageSaveBehavior) -> String {
        switch behavior {
        case .saveToFolder: return "The folder picker starts here."
        case .copyToClipboard: return "Not used for clipboard copies."
        case .saveAlongsideWithSuffix, .overwriteOriginals: return "Pasted images, with no original, go here."
        }
    }
}

// MARK: - Summaries

/// One-line summaries for the General cards and Fine-tuning (G10).
enum ImageStudioSettingsSummary {
    /// Output card footer, e.g. "JPEG · 78% · longest side 2048 px".
    static func output(_ cfg: ImageCompressorConfig) -> String {
        var parts = [cfg.defaultOutputFormat.summaryTitle]
        if ImageStudioSettingsRules.qualityDisabledReason(cfg) == nil {
            parts.append("\(ImageStudioPresets.qualityPercent(cfg.compressionQuality))%")
        }
        parts.append(size(cfg))
        return parts.joined(separator: " · ")
    }

    static func size(_ cfg: ImageCompressorConfig) -> String {
        switch cfg.sizingMode {
        case .noCap:
            return "original size"
        case .maxDimension:
            return "longest side \(ImageCompressorConfig.clampedMaxDimension(cfg.maxDimensionPixels)) px"
        case .percentage:
            return "scale \(ImageCompressorConfig.clampedResizePercent(cfg.resizePercent))%"
        case .exactDimensions:
            let w = ImageCompressorConfig.clampedExactDimension(cfg.exactWidthPixels)
            let h = ImageCompressorConfig.clampedExactDimension(cfg.exactHeightPixels)
            return cfg.exactMaintainAspect ? "fit in \(w) × \(h) px" : "exactly \(w) × \(h) px"
        case .targetSize:
            return "under \(ImageStudioPresets.sizeLabel(kb: ImageStudioPresets.targetSizeKB(cfg.targetSizeBytes)))"
        }
    }

    /// Saving card footer, e.g. "Next to the original, adds \"-compressed\"".
    static func saving(_ cfg: ImageCompressorConfig) -> String {
        let suffix = ImageCompressorConfig.sanitizedSuffix(cfg.filenameSuffix)
        switch cfg.saveBehavior {
        case .saveAlongsideWithSuffix:
            return "Next to the original, adds \"\(suffix)\""
        case .copyToClipboard:
            return "Copied to the clipboard"
        case .saveToFolder:
            return "Asks for a folder, starting in \(cfg.defaultSaveDirectory)"
        case .overwriteOriginals:
            return cfg.trashBackupOnOverwrite
                ? "Replaces the original, old file to Trash"
                : "Replaces the original, no backup"
        }
    }

    /// Status of the keep-copyright quick row in the Privacy card.
    static func keepCopyrightStatus(_ cfg: ImageCompressorConfig) -> String {
        if let reason = ImageStudioSettingsRules.keepCopyrightDisabledReason(cfg) { return reason }
        return cfg.keepIPTCCopyright ? "Title, caption and copyright stay." : "Removed along with the rest."
    }

    /// Status of the shortcut quick row in the launch card.
    static func shortcutStatus(_ cfg: ImageCompressorConfig) -> String {
        if cfg.shortcut.isEmpty { return "No keys set. The button still works." }
        return cfg.enabled ? "Opens Image Studio from any app." : "Off. The button still works."
    }

    /// Fine-tuning disclosure summary, e.g. "Up to 50 images · Subfolders skipped".
    static func fineTuning(_ cfg: ImageCompressorConfig) -> String {
        let limit = ImageCompressorConfig.clampedMaxBatchItems(cfg.maxBatchItems)
        let folders = cfg.recursiveFolderDrop ? "Subfolders included" : "Subfolders skipped"
        return "Up to \(limit) images · \(folders)"
    }
}

// MARK: - Copy

/// Fixed page copy, checked by the layout self-test for length, case and em dashes.
enum ImageStudioSettingsCopy {
    static let launchSectionTitle = "Open Image Studio"
    static let launchTitle = "Studio window"
    static let launchDetail = "Compress, resize, and convert images. No permissions needed."
    static let openButton = "Open Image Studio"
    static let openHelp = "Open the Image Studio window"
    static let openPausedHelp = "Resume Toolbox to open Image Studio"
    static let shortcutTitle = "Shortcut"
    static let shortcutSwitchLabel = "Image Studio shortcut"

    static let defaultsSectionTitle = "Defaults for new batches"
    static let outputCardTitle = "Output"
    static let outputCardDetail = "Format, quality and size of new images."
    static let savingCardTitle = "Saving"
    static let savingCardDetail = "Where exported images go."
    static let privacyTitle = "Remove location and camera info"
    static let privacyDetail = "Strips GPS, camera model and capture time."
    static let keepCopyrightTitle = "Keep title and copyright"

    static let fineTuningTitle = "Fine-tuning"
    static let batchLimitTitle = "Batch limit"
    static let batchLimitSubtitle = "Most images per batch, processed one at a time."
    static let subfoldersTitle = "Include subfolders"
    static let subfoldersSubtitle = "When you drop a folder, look inside its folders too."

    static let formatSectionTitle = "Format and quality"
    static let formatTitle = "Format"
    static let qualityTitle = "Quality"
    static let qualitySubtitle = "Higher keeps more detail. 78% is a good balance."
    static let sizeSectionTitle = "Size"
    static let resizeTitle = "Resize"
    static let maxSideTitle = "Longest side"
    static let maxSideSubtitle = "Smaller images stay as they are."
    static let scaleTitle = "Scale"
    static let scaleSubtitle = "Of the original width and height."
    static let exactTitle = "Width × height"
    static let exactSubtitle = "In pixels, 16 to 16384."
    static let aspectTitle = "Keep aspect ratio"
    static let aspectSubtitle = "Fits inside the size without stretching."
    static let enlargeTitle = "Allow enlarging"
    static let enlargeSubtitle = "Smaller images grow to the size."
    static let fileSizeTitle = "File size"
    static let fileSizeSubtitle = "The largest each exported file may be."
    static let transparencySectionTitle = "Transparency"
    static let jpegBackgroundTitle = "JPEG background"
    static let jpegBackgroundSubtitle = "Fills transparent areas."

    static let whereSectionTitle = "Where"
    static let saveToTitle = "Save to"
    static let suffixTitle = "Name suffix"
    static let folderTitle = "Folder"
    static let chooseFolderButton = "Choose…"
    static let trashTitle = "Move originals to Trash first"
    static let trashSubtitle = "A backup you can put back."
    static let afterExportSectionTitle = "After export"
    static let toastTitle = "Show how much space was saved"
    static let toastSubtitle = "A short note after each export or copy."
    static let closeTitle = "Close Image Studio when done"
    static let closeSubtitle = "Only after a batch finishes without errors."

    /// Every subtitle-like string, for the word-count check.
    static var subtitles: [String] {
        [
            launchDetail, outputCardDetail, savingCardDetail, privacyDetail, batchLimitSubtitle,
            subfoldersSubtitle, qualitySubtitle, maxSideSubtitle, scaleSubtitle, exactSubtitle,
            aspectSubtitle, enlargeSubtitle, fileSizeSubtitle, jpegBackgroundSubtitle,
            trashSubtitle, toastSubtitle, closeSubtitle
        ]
        + ImageOutputFormat.allCases.map(\.settingsCaption)
        + ImageSizingMode.allCases.map(\.settingsExplanation)
        + ImageSaveBehavior.allCases.map(\.settingsExplanation)
        + ImageSaveBehavior.allCases.map(ImageStudioSettingsRules.suffixSubtitle)
        + ImageSaveBehavior.allCases.map(ImageStudioSettingsRules.folderSubtitle)
    }

    /// Every title, for the sentence-case and em dash checks.
    static var titles: [String] {
        [
            launchSectionTitle, launchTitle, shortcutTitle, defaultsSectionTitle, outputCardTitle,
            savingCardTitle, privacyTitle, keepCopyrightTitle, fineTuningTitle, batchLimitTitle,
            subfoldersTitle, formatSectionTitle, formatTitle, qualityTitle, sizeSectionTitle,
            resizeTitle, maxSideTitle, scaleTitle, exactTitle, aspectTitle, enlargeTitle,
            fileSizeTitle, transparencySectionTitle, jpegBackgroundTitle, whereSectionTitle,
            saveToTitle, suffixTitle, folderTitle, trashTitle, afterExportSectionTitle,
            toastTitle, closeTitle
        ]
        + ImageOutputFormat.allCases.map(\.settingsTitle)
        + ImageSizingMode.allCases.map(\.settingsTitle)
        + ImageSaveBehavior.allCases.map(\.settingsTitle)
    }
}
