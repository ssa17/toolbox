import AppKit
import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Snapshots `CGImageDestinationCopyTypeIdentifiers()` so format availability is never hardcoded by OS version.
struct FormatWritabilityProbe: Sendable {
    let writableUTIs: Set<String>

    init() {
        let identifiers = (CGImageDestinationCopyTypeIdentifiers() as? [String]) ?? []
        self.writableUTIs = Set(identifiers)
    }

    init(writableUTIs: Set<String>) {
        self.writableUTIs = writableUTIs
    }

    func canWrite(_ uti: String) -> Bool {
        writableUTIs.contains(uti)
    }

    var supportsAVIF: Bool {
        canWrite("public.avif")
    }

    var availableOutputFormats: [ImageOutputFormat] {
        ImageOutputFormat.allCases.filter { format in
            if format == .avif {
                return supportsAVIF
            }
            if let uti = format.utTypeIdentifier {
                return canWrite(uti) || format == .jpeg || format == .png || format == .heic
            }
            return true
        }
    }
}

/// Crop, rotation, and flip operations applied after EXIF orientation baking.
/// `cropRect` is expressed in post-rotation/flip pixel coordinates with top-left origin.
struct ImageCropTransform: Equatable, Hashable, Sendable {
    var rotationQuarterTurns: Int = 0
    var flipHorizontal: Bool = false
    var flipVertical: Bool = false
    var cropRect: CGRect? = nil

    static let identity = ImageCropTransform()

    var normalizedQuarterTurns: Int {
        ((rotationQuarterTurns % 4) + 4) % 4
    }

    var isIdentity: Bool {
        normalizedQuarterTurns == 0 && !flipHorizontal && !flipVertical && cropRect == nil
    }

    func transformedPixelSize(for uprightSize: CGSize) -> CGSize {
        let swapsAxes = normalizedQuarterTurns % 2 == 1
        return swapsAxes
            ? CGSize(width: uprightSize.height, height: uprightSize.width)
            : uprightSize
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(normalizedQuarterTurns)
        hasher.combine(flipHorizontal)
        hasher.combine(flipVertical)
        if let rect = cropRect {
            hasher.combine(Int(rect.origin.x.rounded()))
            hasher.combine(Int(rect.origin.y.rounded()))
            hasher.combine(Int(rect.size.width.rounded()))
            hasher.combine(Int(rect.size.height.rounded()))
        } else {
            hasher.combine(false)
        }
    }
}

struct ImageCompressionOptions: Equatable, Hashable, Sendable {
    var outputFormat: ImageOutputFormat = .keepOriginal
    var quality: Double = 0.78
    var sizingMode: ImageSizingMode = .noCap
    var maxDimensionPixels: Int = 2048
    var resizePercent: Int = 50
    var exactWidthPixels: Int = 1280
    var exactHeightPixels: Int = 720
    var exactMaintainAspect: Bool = true
    var allowUpscale: Bool = false
    var targetSizeBytes: Int = 512 * 1024
    var stripMetadata: Bool = true
    var keepIPTCCopyright: Bool = false
    var jpegAlphaBackground: ImageOpaqueBackground = .white
    var transform: ImageCropTransform = .identity

    init() {}

    init(config: ImageCompressorConfig, transform: ImageCropTransform = .identity) {
        self.outputFormat = config.defaultOutputFormat
        self.quality = ImageCompressorConfig.clampedQuality(config.compressionQuality)
        self.sizingMode = config.sizingMode
        self.maxDimensionPixels = ImageCompressorConfig.clampedMaxDimension(config.maxDimensionPixels)
        self.resizePercent = ImageCompressorConfig.clampedResizePercent(config.resizePercent)
        self.exactWidthPixels = ImageCompressorConfig.clampedExactDimension(config.exactWidthPixels)
        self.exactHeightPixels = ImageCompressorConfig.clampedExactDimension(config.exactHeightPixels)
        self.exactMaintainAspect = config.exactMaintainAspect
        self.allowUpscale = config.allowUpscale
        self.targetSizeBytes = ImageCompressorConfig.clampedTargetSizeBytes(config.targetSizeBytes)
        self.stripMetadata = config.stripMetadata
        self.keepIPTCCopyright = config.keepIPTCCopyright
        self.jpegAlphaBackground = config.jpegAlphaBackground
        self.transform = transform
    }
}

enum ImageProcessingBadge: Equatable, Hashable, Sendable {
    case metadataStripped
    case metadataKept
    case iptcCopyrightKept
    case typeMismatch(detectedLabel: String)
    case frameReduced(kept: Int, total: Int, unit: String)
    case colorConverted(from: String, to: String)
    case bitDepthConverted(fromBits: Int, toBits: Int)
    case alreadyOptimized
    case targetNotMet(bestBytes: Int)
    case formatFallback(reason: String)

    var label: String {
        switch self {
        case .metadataStripped:
            return "EXIF+GPS stripped"
        case .metadataKept:
            return "Metadata kept"
        case .iptcCopyrightKept:
            return "IPTC copyright kept"
        case .typeMismatch(let detectedLabel):
            return "Type is actually \(detectedLabel)"
        case .frameReduced(let kept, let total, let unit):
            return "\(kept) of \(total) \(unit)"
        case .colorConverted(let from, let to):
            return "\(from) → \(to)"
        case .bitDepthConverted(let fromBits, let toBits):
            return "\(fromBits)-bit → \(toBits)-bit"
        case .alreadyOptimized:
            return "Already optimized"
        case .targetNotMet(let bestBytes):
            let formatted = ByteCountFormatter.string(fromByteCount: Int64(bestBytes), countStyle: .file)
            return "Target not met (best \(formatted))"
        case .formatFallback(let reason):
            return reason
        }
    }

    var isWarning: Bool {
        switch self {
        case .targetNotMet, .typeMismatch, .formatFallback:
            return true
        default:
            return false
        }
    }

    var tooltip: String {
        switch self {
        case .metadataStripped:
            return "Camera details (EXIF) and GPS location coordinates were removed."
        case .metadataKept:
            return "Original photo metadata (camera details and location) was preserved."
        case .iptcCopyrightKept:
            return "IPTC title, caption, and copyright credit were preserved while camera/GPS tags were removed."
        case .typeMismatch(let detectedLabel):
            return "File content is actually \(detectedLabel), even though its extension says otherwise."
        case .frameReduced(let kept, let total, _):
            return "Multi-frame file was exported as \(kept) of \(total) frame(s)."
        case .colorConverted(let from, let to):
            return "Color profile converted from \(from) to \(to) for consistent display."
        case .bitDepthConverted(let fromBits, let toBits):
            return "Color depth reduced from \(fromBits)-bit to \(toBits)-bit per channel."
        case .alreadyOptimized:
            return "Re-encoded output was larger than the input, so original bytes were kept."
        case .targetNotMet(let bestBytes):
            let formatted = ByteCountFormatter.string(fromByteCount: Int64(bestBytes), countStyle: .file)
            return "Could not shrink under target size without exceeding minimum quality (best achieved: \(formatted))."
        case .formatFallback(let reason):
            return "Output format adjusted automatically: \(reason)."
        }
    }
}

enum ImageProcessingError: LocalizedError, Equatable, Sendable {
    case emptyFile
    case undecodable
    case zeroDimensions
    case exceedsMegapixelLimit(megapixels: Double)
    case encodeFailed(String)

    var errorDescription: String? {
        switch self {
        case .emptyFile:
            return "Empty 0-byte file"
        case .undecodable:
            return "Unsupported or corrupted image"
        case .zeroDimensions:
            return "Image has 0×0 dimensions"
        case .exceedsMegapixelLimit(let mp):
            return String(format: "Image exceeds 100 MP limit (%.1f MP)", mp)
        case .encodeFailed(let reason):
            return reason
        }
    }
}

struct ImageProcessingResult: Equatable, Sendable {
    let outputData: Data
    let originalByteCount: Int
    let outputByteCount: Int
    let outputUTI: String
    let outputExtension: String
    let detectedSourceUTI: String
    let sourcePixelSize: CGSize
    let outputPixelSize: CGSize
    let badges: [ImageProcessingBadge]
    let reusedOriginalBytes: Bool
    let targetSizeMet: Bool
    let usedQuality: Double?

    var savedBytes: Int {
        originalByteCount - outputByteCount
    }

    var savedPercent: Double {
        guard originalByteCount > 0 else { return 0 }
        return (Double(originalByteCount - outputByteCount) / Double(originalByteCount)) * 100.0
    }
}

/// Pure, `Sendable`, non-UI image processing engine implementing the 12-step canonical pipeline.
struct ImageProcessingEngine: Sendable {
    static let maxPixelCount = 100_000_000
    static let shared = ImageProcessingEngine()

    private static let sharedCIContext = CIContext(options: [.useSoftwareRenderer: false])

    /// Whitelisted non-location IPTC tags kept when `stripMetadata == true` and `keepIPTCCopyright == true`.
    private static var whitelistedIPTCTags: [CFString] {
        [
            kCGImagePropertyIPTCObjectName,
            kCGImagePropertyIPTCCaptionAbstract,
            kCGImagePropertyIPTCCopyrightNotice,
            kCGImagePropertyIPTCByline,
            kCGImagePropertyIPTCBylineTitle,
            kCGImagePropertyIPTCCredit,
            kCGImagePropertyIPTCSource,
            kCGImagePropertyIPTCHeadline,
            kCGImagePropertyIPTCWriterEditor
        ]
    }

    let writabilityProbe: FormatWritabilityProbe

    init(writabilityProbe: FormatWritabilityProbe = FormatWritabilityProbe()) {
        self.writabilityProbe = writabilityProbe
    }

    // MARK: - Public Entry Points

    func process(
        data: Data,
        sourceExtension: String? = nil,
        options: ImageCompressionOptions
    ) -> Result<ImageProcessingResult, ImageProcessingError> {
        // 1. Ingest & Sniff
        guard !data.isEmpty else {
            return .failure(.emptyFile)
        }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let detectedCFType = CGImageSourceGetType(source) else {
            return .failure(.undecodable)
        }
        let detectedUTI = detectedCFType as String
        let frameCount = CGImageSourceGetCount(source)
        guard frameCount > 0 else {
            return .failure(.undecodable)
        }

        let rawProps = (CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]) ?? [:]
        let propWidth = (rawProps[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue ?? 0
        let propHeight = (rawProps[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue ?? 0

        if propWidth > 0 && propHeight > 0 {
            let pixels = Int64(propWidth) * Int64(propHeight)
            if pixels > Int64(Self.maxPixelCount) {
                return .failure(.exceedsMegapixelLimit(megapixels: Double(pixels) / 1_000_000.0))
            }
        }

        var badges: [ImageProcessingBadge] = []

        if let ext = sourceExtension?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
           !ext.isEmpty,
           let extType = UTType(filenameExtension: ext),
           !isCompatibleExtension(extType.identifier, detectedUTI: detectedUTI) {
            badges.append(.typeMismatch(detectedLabel: Self.displayLabel(forUTI: detectedUTI)))
        }

        if frameCount > 1 {
            let unit = (detectedUTI == UTType.tiff.identifier) ? "pages" : "frames"
            badges.append(.frameReduced(kept: 1, total: frameCount, unit: unit))
        }

        let sourceOrientation = (rawProps[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
        let propHasAlpha = (rawProps[kCGImagePropertyHasAlpha] as? Bool) ?? false
        let propDepth = (rawProps[kCGImagePropertyDepth] as? NSNumber)?.intValue ?? 8
        let propColorModel = rawProps[kCGImagePropertyColorModel] as? String

        // Determine candidate effective UTI before decoding so lossless no-ops can short-circuit.
        let initialFormatResolution = resolveEffectiveFormat(
            requested: options.outputFormat,
            detectedUTI: detectedUTI,
            frameCount: frameCount,
            hasAlpha: propHasAlpha
        )

        if let fallbackReason = initialFormatResolution.fallbackReason {
            badges.append(.formatFallback(reason: fallbackReason))
        }

        let sensitiveMetadataPresent = Self.hasSensitiveMetadata(in: rawProps, keepIPTCCopyright: options.keepIPTCCopyright)
        let propIsNonRGB = (propColorModel != nil && propColorModel != (kCGImagePropertyColorModelRGB as String) && propColorModel != (kCGImagePropertyColorModelGray as String))

        // Layer (a) Regression Guard: pre-decode short-circuit for true no-ops.
        if canPreDecodeShortCircuit(
            dataCount: data.count,
            detectedUTI: detectedUTI,
            effectiveUTI: initialFormatResolution.uti,
            frameCount: frameCount,
            pixelWidth: propWidth,
            pixelHeight: propHeight,
            sourceOrientation: sourceOrientation,
            propDepth: propDepth,
            propIsNonRGB: propIsNonRGB,
            sensitiveMetadataPresent: sensitiveMetadataPresent,
            options: options
        ) {
            var shortCircuitBadges = badges
            shortCircuitBadges.append(.alreadyOptimized)
            let size = CGSize(width: propWidth, height: propHeight)
            return .success(ImageProcessingResult(
                outputData: data,
                originalByteCount: data.count,
                outputByteCount: data.count,
                outputUTI: detectedUTI,
                outputExtension: Self.fileExtension(forUTI: detectedUTI),
                detectedSourceUTI: detectedUTI,
                sourcePixelSize: size,
                outputPixelSize: size,
                badges: shortCircuitBadges,
                reusedOriginalBytes: true,
                targetSizeMet: true,
                usedQuality: nil
            ))
        }

        // 4. Decode frame 0
        guard let decodedImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            return .failure(.undecodable)
        }
        let decodedWidth = decodedImage.width
        let decodedHeight = decodedImage.height
        guard decodedWidth > 0, decodedHeight > 0 else {
            return .failure(.zeroDimensions)
        }
        let decodedPixels = Int64(decodedWidth) * Int64(decodedHeight)
        if decodedPixels > Int64(Self.maxPixelCount) {
            return .failure(.exceedsMegapixelLimit(megapixels: Double(decodedPixels) / 1_000_000.0))
        }

        let actualAlpha = ImageEncoding.hasAlphaChannel(decodedImage)
        let finalFormatResolution = resolveEffectiveFormat(
            requested: options.outputFormat,
            detectedUTI: detectedUTI,
            frameCount: frameCount,
            hasAlpha: actualAlpha
        )
        if finalFormatResolution.fallbackReason != initialFormatResolution.fallbackReason,
           let reason = finalFormatResolution.fallbackReason,
           !badges.contains(.formatFallback(reason: reason)) {
            badges.append(.formatFallback(reason: reason))
        }

        return encodeDecodedImage(
            decodedImage,
            originalData: data,
            sourceProperties: rawProps,
            sourceOrientation: sourceOrientation,
            detectedUTI: detectedUTI,
            frameCount: frameCount,
            effectiveUTI: finalFormatResolution.uti,
            initialBadges: badges,
            allowPostEncodeGuard: true,
            options: options
        )
    }

    /// Processes an in-memory `CGImage` (used by Quick Screenshot hand-off).
    func process(
        cgImage: CGImage,
        options: ImageCompressionOptions
    ) -> Result<ImageProcessingResult, ImageProcessingError> {
        let width = cgImage.width
        let height = cgImage.height
        guard width > 0, height > 0 else {
            return .failure(.zeroDimensions)
        }
        let pixels = Int64(width) * Int64(height)
        if pixels > Int64(Self.maxPixelCount) {
            return .failure(.exceedsMegapixelLimit(megapixels: Double(pixels) / 1_000_000.0))
        }

        let baselinePNG = ImageEncoding.encodePNG(cgImage) ?? Data()
        let hasAlpha = ImageEncoding.hasAlphaChannel(cgImage)
        let effectiveResolution: (uti: String, fallbackReason: String?)
        if options.outputFormat == .keepOriginal {
            effectiveResolution = (UTType.png.identifier, nil)
        } else {
            effectiveResolution = resolveEffectiveFormat(
                requested: options.outputFormat,
                detectedUTI: UTType.png.identifier,
                frameCount: 1,
                hasAlpha: hasAlpha
            )
        }

        var badges: [ImageProcessingBadge] = []
        if let reason = effectiveResolution.fallbackReason {
            badges.append(.formatFallback(reason: reason))
        }

        return encodeDecodedImage(
            cgImage,
            originalData: baselinePNG,
            sourceProperties: [:],
            sourceOrientation: 1,
            detectedUTI: UTType.png.identifier,
            frameCount: 1,
            effectiveUTI: effectiveResolution.uti,
            initialBadges: badges,
            allowPostEncodeGuard: !baselinePNG.isEmpty,
            options: options
        )
    }

    /// Best-practice auto-compress preview: compares the lossless PNG baseline against
    /// high-quality HEIC and JPEG encodes and reports the smallest achievable size. A lossy
    /// result is only reported as a win when it is at least `smartWinThreshold` of the baseline,
    /// so the hint never promises a marginal, quality-degrading gain. The engine is a value type
    /// with no actor isolation, so this is safe to call off the main thread.
    struct SmartEstimate: Equatable, Sendable {
        let byteCount: Int
        let wouldReduce: Bool
        let formatLabel: String
    }

    /// A lossy encode is only adopted (or advertised) when it shrinks the file by at least this
    /// fraction, so we never trade visible quality for a marginal gain.
    static let smartWinThreshold = 0.80
    /// High quality that keeps annotated text/edges crisp.
    static let smartQuality = 0.9

    func smartEstimate(
        cgImage: CGImage,
        jpegAlphaBackground: ImageOpaqueBackground = .white
    ) -> SmartEstimate? {
        guard let baseline = ImageEncoding.encodePNG(cgImage) else { return nil }
        let baselineCount = baseline.count

        var bestCount: Int?
        var bestLabel = ""
        for format in [ImageOutputFormat.heic, .jpeg] {
            if format == .heic, !writabilityProbe.canWrite(UTType.heic.identifier) { continue }
            var opts = ImageCompressionOptions()
            opts.outputFormat = format
            opts.quality = Self.smartQuality
            opts.sizingMode = .noCap
            opts.jpegAlphaBackground = jpegAlphaBackground
            if case .success(let res) = process(cgImage: cgImage, options: opts), !res.reusedOriginalBytes {
                if bestCount == nil || res.outputByteCount < bestCount! {
                    bestCount = res.outputByteCount
                    bestLabel = format == .heic ? "HEIC" : "JPEG"
                }
            }
        }

        if let bestCount, Double(bestCount) <= Double(baselineCount) * Self.smartWinThreshold {
            return SmartEstimate(byteCount: bestCount, wouldReduce: true, formatLabel: bestLabel)
        }
        return SmartEstimate(byteCount: baselineCount, wouldReduce: false, formatLabel: "PNG")
    }

    // MARK: - Core Pipeline Execution

    private func encodeDecodedImage(
        _ decodedImage: CGImage,
        originalData: Data,
        sourceProperties: [CFString: Any],
        sourceOrientation: Int,
        detectedUTI: String,
        frameCount: Int,
        effectiveUTI: String,
        initialBadges: [ImageProcessingBadge],
        allowPostEncodeGuard: Bool,
        options: ImageCompressionOptions
    ) -> Result<ImageProcessingResult, ImageProcessingError> {
        var badges = initialBadges

        // Step 9 & 10: Color space & Bit depth inspection
        let sourceBits = max(
            decodedImage.bitsPerComponent,
            (sourceProperties[kCGImagePropertyDepth] as? NSNumber)?.intValue ?? decodedImage.bitsPerComponent
        )
        let didConvertBitDepth = sourceBits > 8
        if didConvertBitDepth {
            badges.append(.bitDepthConverted(fromBits: sourceBits, toBits: 8))
        }

        let targetColorDecision = resolveTargetColorSpace(
            for: decodedImage,
            effectiveUTI: effectiveUTI
        )
        if let conversionBadge = targetColorDecision.badge {
            badges.append(conversionBadge)
        }

        // Step 5: EXIF orientation baking (+ color/bit-depth normalization when needed)
        var workingImage: CGImage
        let needsColorOrDepthRender = didConvertBitDepth || targetColorDecision.didConvert
        if sourceOrientation != 1 || needsColorOrDepthRender {
            guard let baked = bakeOrientationAndNormalize(
                decodedImage,
                exifOrientation: sourceOrientation,
                targetColorSpace: targetColorDecision.colorSpace
            ) else {
                return .failure(.encodeFailed("Failed to normalize image orientation/color space"))
            }
            workingImage = baked
        } else {
            workingImage = decodedImage
        }

        let uprightSourceSize = CGSize(width: workingImage.width, height: workingImage.height)

        // Step 6: User transforms (rotate/flip -> crop in transformed pixel space)
        if !options.transform.isIdentity {
            guard let transformed = applyTransform(
                to: workingImage,
                transform: options.transform,
                colorSpace: targetColorDecision.colorSpace
            ) else {
                return .failure(.encodeFailed("Failed to apply crop/rotate transform"))
            }
            workingImage = transformed
        }

        // Step 8: Destination metadata properties
        let metadataProps = buildDestinationProperties(
            sourceProperties: sourceProperties,
            stripMetadata: options.stripMetadata,
            keepIPTCCopyright: options.keepIPTCCopyright,
            targetColorSpace: targetColorDecision.colorSpace
        )

        let hadSensitiveMetadata = Self.hasSensitiveMetadata(in: sourceProperties, keepIPTCCopyright: false)
        if options.stripMetadata {
            if hadSensitiveMetadata {
                badges.append(.metadataStripped)
            }
            if options.keepIPTCCopyright, Self.hasWhitelistedIPTC(in: sourceProperties) {
                badges.append(.iptcCopyrightKept)
            }
        } else if hadSensitiveMetadata {
            badges.append(.metadataKept)
        }

        let clampedQuality = ImageCompressorConfig.clampedQuality(options.quality)
        let isLossy = Self.isLossyUTI(effectiveUTI)

        // Step 7, 11, 12: Sizing, Alpha compositing, Encode (with target-size search if requested)
        var finalData: Data
        var finalImage = workingImage
        var usedQuality: Double? = isLossy ? clampedQuality : nil
        var targetSizeMet = true
        var didResize = false

        switch options.sizingMode {
        case .noCap:
            guard let encoded = encodeSingle(
                workingImage,
                uti: effectiveUTI,
                quality: clampedQuality,
                jpegBackground: options.jpegAlphaBackground,
                targetColorSpace: targetColorDecision.colorSpace,
                properties: metadataProps
            ) else {
                return .failure(.encodeFailed("Could not encode as \(Self.displayLabel(forUTI: effectiveUTI))"))
            }
            finalData = encoded

        case .maxDimension:
            let cap = ImageCompressorConfig.clampedMaxDimension(options.maxDimensionPixels)
            if max(workingImage.width, workingImage.height) > cap,
               let downscaled = downscale(workingImage, maxDimension: cap, colorSpace: targetColorDecision.colorSpace) {
                finalImage = downscaled
                didResize = true
            }
            guard let encoded = encodeSingle(
                finalImage,
                uti: effectiveUTI,
                quality: clampedQuality,
                jpegBackground: options.jpegAlphaBackground,
                targetColorSpace: targetColorDecision.colorSpace,
                properties: metadataProps
            ) else {
                return .failure(.encodeFailed("Could not encode as \(Self.displayLabel(forUTI: effectiveUTI))"))
            }
            finalData = encoded

        case .percentage:
            let pct = ImageCompressorConfig.clampedResizePercent(options.resizePercent)
            if pct < 100 {
                let dstW = max(1, Int((Double(workingImage.width) * Double(pct) / 100.0).rounded()))
                let dstH = max(1, Int((Double(workingImage.height) * Double(pct) / 100.0).rounded()))
                if (dstW != workingImage.width || dstH != workingImage.height),
                   let resized = resize(workingImage, toWidth: dstW, height: dstH, colorSpace: targetColorDecision.colorSpace) {
                    finalImage = resized
                    didResize = true
                }
            }
            guard let encoded = encodeSingle(
                finalImage,
                uti: effectiveUTI,
                quality: clampedQuality,
                jpegBackground: options.jpegAlphaBackground,
                targetColorSpace: targetColorDecision.colorSpace,
                properties: metadataProps
            ) else {
                return .failure(.encodeFailed("Could not encode as \(Self.displayLabel(forUTI: effectiveUTI))"))
            }
            finalData = encoded

        case .exactDimensions:
            let targetSize = Self.resolvedExactDimensions(
                sourceWidth: workingImage.width,
                sourceHeight: workingImage.height,
                targetWidth: ImageCompressorConfig.clampedExactDimension(options.exactWidthPixels),
                targetHeight: ImageCompressorConfig.clampedExactDimension(options.exactHeightPixels),
                maintainAspect: options.exactMaintainAspect,
                allowUpscale: options.allowUpscale
            )
            if (targetSize.width != workingImage.width || targetSize.height != workingImage.height),
               let resized = resize(workingImage, toWidth: targetSize.width, height: targetSize.height, colorSpace: targetColorDecision.colorSpace) {
                finalImage = resized
                didResize = true
            }
            guard let encoded = encodeSingle(
                finalImage,
                uti: effectiveUTI,
                quality: clampedQuality,
                jpegBackground: options.jpegAlphaBackground,
                targetColorSpace: targetColorDecision.colorSpace,
                properties: metadataProps
            ) else {
                return .failure(.encodeFailed("Could not encode as \(Self.displayLabel(forUTI: effectiveUTI))"))
            }
            finalData = encoded

        case .targetSize:
            let targetBytes = ImageCompressorConfig.clampedTargetSizeBytes(options.targetSizeBytes)
            let searchOutcome = encodeForTargetSize(
                workingImage,
                uti: effectiveUTI,
                targetBytes: targetBytes,
                isLossy: isLossy,
                jpegBackground: options.jpegAlphaBackground,
                targetColorSpace: targetColorDecision.colorSpace,
                properties: metadataProps
            )
            guard let searchOutcome else {
                return .failure(.encodeFailed("Could not encode as \(Self.displayLabel(forUTI: effectiveUTI))"))
            }
            finalData = searchOutcome.data
            finalImage = searchOutcome.image
            usedQuality = searchOutcome.quality
            targetSizeMet = searchOutcome.metTarget
            didResize = (finalImage.width != workingImage.width || finalImage.height != workingImage.height)
            if !targetSizeMet {
                badges.append(.targetNotMet(bestBytes: finalData.count))
            }
        }

        // Layer (b) Regression Guard (post-encode)
        let didStripSensitive = options.stripMetadata && Self.hasSensitiveMetadata(in: sourceProperties, keepIPTCCopyright: options.keepIPTCCopyright)
        let isPureNoOpForPostGuard = allowPostEncodeGuard
            && !originalData.isEmpty
            && effectiveUTI == detectedUTI
            && frameCount <= 1
            && options.transform.isIdentity
            && sourceOrientation == 1
            && !didResize
            && !didStripSensitive
            && !didConvertBitDepth
            && !targetColorDecision.didConvert

        if isPureNoOpForPostGuard && finalData.count >= originalData.count {
            var guardBadges = initialBadges
            guardBadges.append(.alreadyOptimized)
            return .success(ImageProcessingResult(
                outputData: originalData,
                originalByteCount: originalData.count,
                outputByteCount: originalData.count,
                outputUTI: detectedUTI,
                outputExtension: Self.fileExtension(forUTI: detectedUTI),
                detectedSourceUTI: detectedUTI,
                sourcePixelSize: uprightSourceSize,
                outputPixelSize: uprightSourceSize,
                badges: guardBadges,
                reusedOriginalBytes: true,
                targetSizeMet: targetSizeMet,
                usedQuality: nil
            ))
        }

        return .success(ImageProcessingResult(
            outputData: finalData,
            originalByteCount: originalData.count,
            outputByteCount: finalData.count,
            outputUTI: effectiveUTI,
            outputExtension: Self.fileExtension(forUTI: effectiveUTI),
            detectedSourceUTI: detectedUTI,
            sourcePixelSize: uprightSourceSize,
            outputPixelSize: CGSize(width: finalImage.width, height: finalImage.height),
            badges: badges,
            reusedOriginalBytes: false,
            targetSizeMet: targetSizeMet,
            usedQuality: usedQuality
        ))
    }

    // MARK: - Format Resolution & Pre-Decode Guard

    private func resolveEffectiveFormat(
        requested: ImageOutputFormat,
        detectedUTI: String,
        frameCount: Int,
        hasAlpha: Bool
    ) -> (uti: String, fallbackReason: String?) {
        let fallbackUTI = hasAlpha ? UTType.png.identifier : UTType.jpeg.identifier

        switch requested {
        case .jpeg:
            return (UTType.jpeg.identifier, nil)
        case .png:
            return (UTType.png.identifier, nil)
        case .heic:
            if writabilityProbe.canWrite(UTType.heic.identifier) {
                return (UTType.heic.identifier, nil)
            }
            return (fallbackUTI, "HEIC unavailable → \(Self.displayLabel(forUTI: fallbackUTI))")
        case .avif:
            if writabilityProbe.supportsAVIF {
                return ("public.avif", nil)
            }
            return (fallbackUTI, "AVIF unavailable → \(Self.displayLabel(forUTI: fallbackUTI))")
        case .keepOriginal:
            if detectedUTI == "org.webmproject.webp" {
                return (fallbackUTI, "WebP read-only → \(Self.displayLabel(forUTI: fallbackUTI))")
            }
            if detectedUTI == UTType.png.identifier && frameCount > 1 {
                // APNG frame 0
                return (fallbackUTI, nil)
            }
            if detectedUTI == UTType.gif.identifier {
                if writabilityProbe.canWrite(UTType.gif.identifier) {
                    return (UTType.gif.identifier, nil)
                }
                return (fallbackUTI, "GIF unwritable → \(Self.displayLabel(forUTI: fallbackUTI))")
            }
            if detectedUTI == UTType.tiff.identifier {
                if writabilityProbe.canWrite(UTType.tiff.identifier) {
                    return (UTType.tiff.identifier, nil)
                }
                return (fallbackUTI, "TIFF unwritable → \(Self.displayLabel(forUTI: fallbackUTI))")
            }
            if writabilityProbe.canWrite(detectedUTI) {
                return (detectedUTI, nil)
            }
            return (fallbackUTI, "\(Self.displayLabel(forUTI: detectedUTI)) read-only → \(Self.displayLabel(forUTI: fallbackUTI))")
        }
    }

    private func canPreDecodeShortCircuit(
        dataCount: Int,
        detectedUTI: String,
        effectiveUTI: String,
        frameCount: Int,
        pixelWidth: Int,
        pixelHeight: Int,
        sourceOrientation: Int,
        propDepth: Int,
        propIsNonRGB: Bool,
        sensitiveMetadataPresent: Bool,
        options: ImageCompressionOptions
    ) -> Bool {
        guard effectiveUTI == detectedUTI,
              writabilityProbe.canWrite(effectiveUTI),
              frameCount <= 1,
              pixelWidth > 0, pixelHeight > 0,
              options.transform.isIdentity,
              sourceOrientation == 1,
              propDepth <= 8,
              !propIsNonRGB else {
            return false
        }

        if options.stripMetadata && sensitiveMetadataPresent {
            return false
        }

        switch options.sizingMode {
        case .noCap:
            break
        case .maxDimension:
            if max(pixelWidth, pixelHeight) > ImageCompressorConfig.clampedMaxDimension(options.maxDimensionPixels) {
                return false
            }
        case .percentage:
            if ImageCompressorConfig.clampedResizePercent(options.resizePercent) < 100 {
                return false
            }
        case .exactDimensions:
            let resolved = Self.resolvedExactDimensions(
                sourceWidth: pixelWidth,
                sourceHeight: pixelHeight,
                targetWidth: ImageCompressorConfig.clampedExactDimension(options.exactWidthPixels),
                targetHeight: ImageCompressorConfig.clampedExactDimension(options.exactHeightPixels),
                maintainAspect: options.exactMaintainAspect,
                allowUpscale: options.allowUpscale
            )
            if resolved.width != pixelWidth || resolved.height != pixelHeight {
                return false
            }
        case .targetSize:
            if dataCount > ImageCompressorConfig.clampedTargetSizeBytes(options.targetSizeBytes) {
                return false
            }
        }

        if !Self.isLossyUTI(effectiveUTI) {
            return true
        }

        if options.sizingMode == .targetSize {
            return true
        }

        return options.quality >= 0.995
    }

    // MARK: - Orientation, Color Space, Transforms, Sizing

    private func resolveTargetColorSpace(
        for image: CGImage,
        effectiveUTI: String
    ) -> (colorSpace: CGColorSpace, didConvert: Bool, badge: ImageProcessingBadge?) {
        let srgb = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let cs = image.colorSpace else {
            return (srgb, false, nil)
        }
        switch cs.model {
        case .cmyk:
            return (srgb, true, .colorConverted(from: "CMYK", to: "sRGB"))
        case .rgb:
            let supportsWideGamut = effectiveUTI != UTType.gif.identifier && effectiveUTI != "com.microsoft.bmp"
            if supportsWideGamut {
                return (cs, false, nil)
            }
            if cs.name == CGColorSpace.sRGB {
                return (cs, false, nil)
            }
            let name = Self.friendlyColorSpaceName(cs)
            return (srgb, true, .colorConverted(from: name, to: "sRGB"))
        case .monochrome:
            let supportsGrayICC = effectiveUTI != UTType.gif.identifier
            return supportsGrayICC ? (cs, false, nil) : (srgb, true, .colorConverted(from: "Grayscale", to: "sRGB"))
        default:
            return (srgb, true, .colorConverted(from: Self.friendlyColorSpaceName(cs), to: "sRGB"))
        }
    }

    private func bakeOrientationAndNormalize(
        _ image: CGImage,
        exifOrientation: Int,
        targetColorSpace: CGColorSpace
    ) -> CGImage? {
        let renderColorSpace: CGColorSpace
        if targetColorSpace.model == .monochrome {
            renderColorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        } else {
            renderColorSpace = targetColorSpace
        }

        if exifOrientation != 1 {
            let ci = CIImage(cgImage: image).oriented(forExifOrientation: Int32(exifOrientation))
            let extent = ci.extent.integral
            guard extent.width > 0, extent.height > 0 else { return nil }
            let translated = ci.transformed(by: CGAffineTransform(translationX: -extent.origin.x, y: -extent.origin.y))
            let targetRect = CGRect(origin: .zero, size: extent.size)
            return Self.sharedCIContext.createCGImage(
                translated,
                from: targetRect,
                format: .RGBA8,
                colorSpace: renderColorSpace
            )
        }

        let width = image.width
        let height = image.height
        let hasAlpha = ImageEncoding.hasAlphaChannel(image)
        let alphaInfo: CGImageAlphaInfo = hasAlpha ? .premultipliedLast : .noneSkipLast
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: renderColorSpace,
            bitmapInfo: alphaInfo.rawValue
        ) else {
            return nil
        }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return ctx.makeImage()
    }

    private func applyTransform(
        to image: CGImage,
        transform: ImageCropTransform,
        colorSpace: CGColorSpace
    ) -> CGImage? {
        var current = image
        let turns = transform.normalizedQuarterTurns

        if turns != 0 || transform.flipHorizontal || transform.flipVertical {
            let srcW = CGFloat(current.width)
            let srcH = CGFloat(current.height)
            let outW = (turns % 2 == 1) ? current.height : current.width
            let outH = (turns % 2 == 1) ? current.width : current.height
            let renderCS = (colorSpace.model == .monochrome) ? CGColorSpace(name: CGColorSpace.sRGB)! : colorSpace
            let alphaInfo: CGImageAlphaInfo = ImageEncoding.hasAlphaChannel(current) ? .premultipliedLast : .noneSkipLast

            guard let ctx = CGContext(
                data: nil,
                width: outW,
                height: outH,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: renderCS,
                bitmapInfo: alphaInfo.rawValue
            ) else {
                return nil
            }
            ctx.interpolationQuality = .high

            if transform.flipHorizontal {
                ctx.translateBy(x: CGFloat(outW), y: 0)
                ctx.scaleBy(x: -1, y: 1)
            }
            if transform.flipVertical {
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

            ctx.draw(current, in: CGRect(x: 0, y: 0, width: srcW, height: srcH))
            guard let transformed = ctx.makeImage() else { return nil }
            current = transformed
        }

        if let rawCrop = transform.cropRect {
            let maxW = current.width
            let maxH = current.height
            let x = max(0, min(maxW - 1, Int(rawCrop.origin.x.rounded())))
            let y = max(0, min(maxH - 1, Int(rawCrop.origin.y.rounded())))
            let w = max(1, min(maxW - x, Int(rawCrop.size.width.rounded())))
            let h = max(1, min(maxH - y, Int(rawCrop.size.height.rounded())))
            let clamped = CGRect(x: x, y: y, width: w, height: h)
            guard let cropped = current.cropping(to: clamped) else {
                return nil
            }
            current = cropped
        }

        return current
    }

    static func resolvedExactDimensions(
        sourceWidth: Int,
        sourceHeight: Int,
        targetWidth: Int,
        targetHeight: Int,
        maintainAspect: Bool,
        allowUpscale: Bool
    ) -> (width: Int, height: Int) {
        guard sourceWidth > 0, sourceHeight > 0 else {
            return (max(1, targetWidth), max(1, targetHeight))
        }
        if maintainAspect {
            let scaleX = Double(targetWidth) / Double(sourceWidth)
            let scaleY = Double(targetHeight) / Double(sourceHeight)
            var scale = min(scaleX, scaleY)
            if !allowUpscale {
                scale = min(1.0, scale)
            }
            return (
                max(1, Int((Double(sourceWidth) * scale).rounded())),
                max(1, Int((Double(sourceHeight) * scale).rounded()))
            )
        }
        let w = allowUpscale ? targetWidth : min(sourceWidth, targetWidth)
        let h = allowUpscale ? targetHeight : min(sourceHeight, targetHeight)
        return (max(1, w), max(1, h))
    }

    private func downscale(
        _ image: CGImage,
        maxDimension: Int,
        colorSpace: CGColorSpace
    ) -> CGImage? {
        let srcW = image.width
        let srcH = image.height
        let longest = max(srcW, srcH)
        guard longest > maxDimension, maxDimension >= 1 else {
            return image
        }
        let scale = Double(maxDimension) / Double(longest)
        let dstW = max(1, Int((Double(srcW) * scale).rounded()))
        let dstH = max(1, Int((Double(srcH) * scale).rounded()))
        return resize(image, toWidth: dstW, height: dstH, colorSpace: colorSpace)
    }

    private func resize(
        _ image: CGImage,
        toWidth dstW: Int,
        height dstH: Int,
        colorSpace: CGColorSpace
    ) -> CGImage? {
        guard dstW > 0, dstH > 0 else { return nil }
        let renderCS = (colorSpace.model == .monochrome) ? CGColorSpace(name: CGColorSpace.sRGB)! : colorSpace
        let alphaInfo: CGImageAlphaInfo = ImageEncoding.hasAlphaChannel(image) ? .premultipliedLast : .noneSkipLast
        guard let ctx = CGContext(
            data: nil,
            width: dstW,
            height: dstH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: renderCS,
            bitmapInfo: alphaInfo.rawValue
        ) else {
            return nil
        }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: dstW, height: dstH))
        return ctx.makeImage()
    }

    // MARK: - Metadata Construction

    private func buildDestinationProperties(
        sourceProperties: [CFString: Any],
        stripMetadata: Bool,
        keepIPTCCopyright: Bool,
        targetColorSpace: CGColorSpace
    ) -> [CFString: Any] {
        var props: [CFString: Any] = [
            kCGImagePropertyOrientation: 1
        ]
        if let profileName = targetColorSpace.name {
            props[kCGImagePropertyProfileName] = profileName
        }

        if stripMetadata {
            if keepIPTCCopyright,
               let sourceIPTC = sourceProperties[kCGImagePropertyIPTCDictionary] as? [CFString: Any] {
                var keptIPTC: [CFString: Any] = [:]
                for key in Self.whitelistedIPTCTags {
                    if let val = sourceIPTC[key] {
                        keptIPTC[key] = val
                    }
                }
                if !keptIPTC.isEmpty {
                    props[kCGImagePropertyIPTCDictionary] = keptIPTC
                }
            }
            return props
        }

        // Keep metadata: copy standard dictionaries, forcing orientation 1.
        for key in [
            kCGImagePropertyExifDictionary,
            kCGImagePropertyGPSDictionary,
            kCGImagePropertyIPTCDictionary,
            kCGImagePropertyExifAuxDictionary
        ] {
            if let value = sourceProperties[key] {
                props[key] = value
            }
        }
        if var tiff = sourceProperties[kCGImagePropertyTIFFDictionary] as? [CFString: Any] {
            tiff[kCGImagePropertyTIFFOrientation] = 1
            props[kCGImagePropertyTIFFDictionary] = tiff
        }
        return props
    }

    private static func hasSensitiveMetadata(
        in properties: [CFString: Any],
        keepIPTCCopyright: Bool
    ) -> Bool {
        if let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any] {
            let structuralExif: Set<CFString> = [
                kCGImagePropertyExifColorSpace,
                kCGImagePropertyExifPixelXDimension,
                kCGImagePropertyExifPixelYDimension
            ]
            if exif.keys.contains(where: { !structuralExif.contains($0) }) {
                return true
            }
        }
        if let gps = properties[kCGImagePropertyGPSDictionary] as? [AnyHashable: Any], !gps.isEmpty {
            return true
        }
        if let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any] {
            let nonOrientation = tiff.keys.filter { $0 != kCGImagePropertyTIFFOrientation }
            if !nonOrientation.isEmpty { return true }
        }
        if let aux = properties[kCGImagePropertyExifAuxDictionary] as? [AnyHashable: Any], !aux.isEmpty {
            return true
        }
        if let iptc = properties[kCGImagePropertyIPTCDictionary] as? [CFString: Any], !iptc.isEmpty {
            if !keepIPTCCopyright {
                return true
            }
            let whitelist = Set(whitelistedIPTCTags)
            if iptc.keys.contains(where: { !whitelist.contains($0) }) {
                return true
            }
        }
        return false
    }

    private static func hasWhitelistedIPTC(in properties: [CFString: Any]) -> Bool {
        guard let iptc = properties[kCGImagePropertyIPTCDictionary] as? [CFString: Any] else {
            return false
        }
        return whitelistedIPTCTags.contains { iptc[$0] != nil }
    }

    // MARK: - Encoding & Target-Size Search

    private func encodeSingle(
        _ image: CGImage,
        uti: String,
        quality: Double,
        jpegBackground: ImageOpaqueBackground,
        targetColorSpace: CGColorSpace,
        properties: [CFString: Any]
    ) -> Data? {
        if uti == UTType.jpeg.identifier {
            return ImageEncoding.encodeJPEG(
                image,
                quality: quality,
                background: jpegBackground,
                targetColorSpace: targetColorSpace,
                properties: properties
            )
        }
        if uti == UTType.png.identifier {
            return ImageEncoding.encodePNG(image, properties: properties)
        }

        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, uti as CFString, 1, nil) else {
            return nil
        }
        var destProps = properties
        if Self.isLossyUTI(uti) {
            destProps[kCGImageDestinationLossyCompressionQuality] = min(max(quality, 0.10), 1.0)
        }
        CGImageDestinationAddImage(dest, image, destProps as CFDictionary)
        guard CGImageDestinationFinalize(dest) else {
            return nil
        }
        return data as Data
    }

    private func encodeForTargetSize(
        _ image: CGImage,
        uti: String,
        targetBytes: Int,
        isLossy: Bool,
        jpegBackground: ImageOpaqueBackground,
        targetColorSpace: CGColorSpace,
        properties: [CFString: Any]
    ) -> (data: Data, image: CGImage, quality: Double?, metTarget: Bool)? {
        if isLossy {
            var low = 0.10
            var high = 0.95
            var bestFitting: (data: Data, quality: Double)?
            var smallestSeen: (data: Data, quality: Double)?

            for _ in 0..<6 {
                let mid = (low + high) / 2.0
                guard let candidate = encodeSingle(
                    image,
                    uti: uti,
                    quality: mid,
                    jpegBackground: jpegBackground,
                    targetColorSpace: targetColorSpace,
                    properties: properties
                ) else {
                    break
                }
                if smallestSeen == nil || candidate.count < smallestSeen!.data.count {
                    smallestSeen = (candidate, mid)
                }
                if candidate.count <= targetBytes {
                    bestFitting = (candidate, mid)
                    low = mid
                } else {
                    high = mid
                }
            }

            if let bestFitting {
                return (bestFitting.data, image, bestFitting.quality, true)
            }

            // Try minimum quality 0.10 explicitly before downscaling
            if let minQData = encodeSingle(
                image,
                uti: uti,
                quality: 0.10,
                jpegBackground: jpegBackground,
                targetColorSpace: targetColorSpace,
                properties: properties
            ) {
                if smallestSeen == nil || minQData.count < smallestSeen!.data.count {
                    smallestSeen = (minQData, 0.10)
                }
                if minQData.count <= targetBytes {
                    return (minQData, image, 0.10, true)
                }
            }

            // Still over target: binary-search max dimension (up to 5 iterations) at quality 0.10
            let longest = max(image.width, image.height)
            if longest > 64 {
                var dimLow = 64
                var dimHigh = longest - 1
                var bestScaled: (data: Data, image: CGImage)?
                var smallestScaled: (data: Data, image: CGImage)?

                for _ in 0..<5 where dimLow <= dimHigh {
                    let midDim = (dimLow + dimHigh) / 2
                    guard let scaled = downscale(image, maxDimension: midDim, colorSpace: targetColorSpace),
                          let candidate = encodeSingle(
                            scaled,
                            uti: uti,
                            quality: 0.10,
                            jpegBackground: jpegBackground,
                            targetColorSpace: targetColorSpace,
                            properties: properties
                          ) else {
                        break
                    }
                    if smallestScaled == nil || candidate.count < smallestScaled!.data.count {
                        smallestScaled = (candidate, scaled)
                    }
                    if candidate.count <= targetBytes {
                        bestScaled = (candidate, scaled)
                        dimLow = midDim + 1
                    } else {
                        dimHigh = midDim - 1
                    }
                }

                if let bestScaled {
                    return (bestScaled.data, bestScaled.image, 0.10, true)
                }
                if let smallestScaled,
                   smallestSeen == nil || smallestScaled.data.count < smallestSeen!.data.count {
                    return (smallestScaled.data, smallestScaled.image, 0.10, false)
                }
            }

            if let smallestSeen {
                return (smallestSeen.data, image, smallestSeen.quality, false)
            }
            return nil
        }

        // Lossless (e.g. PNG): first check full size, then binary-search max dimension.
        guard let fullEncoded = encodeSingle(
            image,
            uti: uti,
            quality: 1.0,
            jpegBackground: jpegBackground,
            targetColorSpace: targetColorSpace,
            properties: properties
        ) else {
            return nil
        }
        if fullEncoded.count <= targetBytes {
            return (fullEncoded, image, nil, true)
        }

        let longest = max(image.width, image.height)
        var smallest: (data: Data, image: CGImage) = (fullEncoded, image)
        var bestFit: (data: Data, image: CGImage)?
        var dimLow = 64
        var dimHigh = max(64, longest - 1)

        for _ in 0..<6 where dimLow <= dimHigh {
            let midDim = (dimLow + dimHigh) / 2
            guard let scaled = downscale(image, maxDimension: midDim, colorSpace: targetColorSpace),
                  let candidate = encodeSingle(
                    scaled,
                    uti: uti,
                    quality: 1.0,
                    jpegBackground: jpegBackground,
                    targetColorSpace: targetColorSpace,
                    properties: properties
                  ) else {
                break
            }
            if candidate.count < smallest.data.count {
                smallest = (candidate, scaled)
            }
            if candidate.count <= targetBytes {
                bestFit = (candidate, scaled)
                dimLow = midDim + 1
            } else {
                dimHigh = midDim - 1
            }
        }

        if let bestFit {
            return (bestFit.data, bestFit.image, nil, true)
        }
        return (smallest.data, smallest.image, nil, false)
    }

    // MARK: - UTI Helpers

    static func isLossyUTI(_ uti: String) -> Bool {
        uti == UTType.jpeg.identifier || uti == UTType.heic.identifier || uti == "public.avif"
    }

    static func fileExtension(forUTI uti: String) -> String {
        switch uti {
        case UTType.jpeg.identifier: return "jpg"
        case UTType.png.identifier: return "png"
        case UTType.heic.identifier: return "heic"
        case "public.avif": return "avif"
        case UTType.tiff.identifier: return "tiff"
        case UTType.gif.identifier: return "gif"
        case "com.microsoft.bmp": return "bmp"
        default:
            return UTType(uti)?.preferredFilenameExtension ?? "png"
        }
    }

    static func displayLabel(forUTI uti: String) -> String {
        switch uti {
        case UTType.jpeg.identifier: return "JPEG"
        case UTType.png.identifier: return "PNG"
        case UTType.heic.identifier: return "HEIC"
        case "public.avif": return "AVIF"
        case UTType.tiff.identifier: return "TIFF"
        case UTType.gif.identifier: return "GIF"
        case "com.microsoft.bmp": return "BMP"
        case "org.webmproject.webp": return "WebP"
        default:
            return UTType(uti)?.localizedDescription?.uppercased() ?? uti
        }
    }

    private func isCompatibleExtension(_ extUTI: String, detectedUTI: String) -> Bool {
        if extUTI == detectedUTI { return true }
        if let t1 = UTType(extUTI), let t2 = UTType(detectedUTI) {
            return t1.conforms(to: t2) || t2.conforms(to: t1)
        }
        return false
    }

    private static func friendlyColorSpaceName(_ cs: CGColorSpace) -> String {
        guard let name = cs.name as String? else { return "Wide RGB" }
        if name.contains("DisplayP3") { return "Display P3" }
        if name.contains("AdobeRGB") { return "Adobe RGB" }
        if name.contains("sRGB") { return "sRGB" }
        return name.replacingOccurrences(of: "kCGColorSpace", with: "")
    }
}

// MARK: - Output Naming, Pasteboard, & Atomic Overwrite

enum ImageOutputFileOps {
    enum FileOpError: LocalizedError, Equatable {
        case readOnlyFolder(String)
        case writeFailed(String)

        var errorDescription: String? {
            switch self {
            case .readOnlyFolder(let msg): return msg
            case .writeFailed(let msg): return msg
            }
        }
    }

    struct OverwriteOutcome {
        let writtenURL: URL
        let trashedBackupURL: URL?
        let degradedToSaveAlongside: Bool
    }

    nonisolated static func resolveSaveAlongsideURL(
        originalURL: URL?,
        fallbackStem: String,
        suffix: String,
        outputExtension: String,
        fallbackDirectory: URL
    ) -> URL {
        let dirURL = originalURL?.deletingLastPathComponent() ?? fallbackDirectory
        let rawStem = originalURL?.deletingPathExtension().lastPathComponent ?? fallbackStem
        let stem = ImageEncoding.sanitizeFilenameStem(rawStem, fallback: "image")
        let cleanSuffix = ImageCompressorConfig.sanitizedSuffix(suffix)
        let preferred = "\(stem)\(cleanSuffix).\(outputExtension)"
        return ImageEncoding.uniqueFileURL(in: dirURL, preferredFilename: preferred, collisionSeparator: "-")
    }

    nonisolated static func resolveSaveToFolderURL(
        folderURL: URL,
        originalStem: String,
        suffix: String,
        outputExtension: String
    ) -> URL {
        let stem = ImageEncoding.sanitizeFilenameStem(originalStem, fallback: "image")
        let cleanSuffix = ImageCompressorConfig.sanitizedSuffix(suffix)
        let preferred = "\(stem)\(cleanSuffix).\(outputExtension)"
        return ImageEncoding.uniqueFileURL(in: folderURL, preferredFilename: preferred, collisionSeparator: "-")
    }

    /// Atomically overwrites `originalURL` when `effectiveUTI == detectedSourceUTI`; otherwise degrades to Save Alongside.
    nonisolated static func atomicOverwrite(
        originalURL: URL,
        newData: Data,
        effectiveUTI: String,
        detectedSourceUTI: String,
        trashBackup: Bool,
        filenameSuffix: String,
        replaceAction: ((URL, URL) throws -> Void)? = nil
    ) -> Result<OverwriteOutcome, FileOpError> {
        let fm = FileManager.default
        let resolvedOriginal = originalURL.resolvingSymlinksInPath()
        let parentDir = resolvedOriginal.deletingLastPathComponent()

        guard fm.isWritableFile(atPath: parentDir.path) else {
            return .failure(.readOnlyFolder("Read-only folder: \(parentDir.lastPathComponent)"))
        }

        // Format-change exception: never write mismatched bytes onto original extension.
        if effectiveUTI != detectedSourceUTI {
            let ext = ImageProcessingEngine.fileExtension(forUTI: effectiveUTI)
            let alongside = resolveSaveAlongsideURL(
                originalURL: resolvedOriginal,
                fallbackStem: resolvedOriginal.deletingPathExtension().lastPathComponent,
                suffix: filenameSuffix,
                outputExtension: ext,
                fallbackDirectory: parentDir
            )
            do {
                try newData.write(to: alongside, options: .atomic)
                try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: alongside.path)
                return .success(OverwriteOutcome(
                    writtenURL: alongside,
                    trashedBackupURL: nil,
                    degradedToSaveAlongside: true
                ))
            } catch {
                return .failure(.writeFailed(error.localizedDescription))
            }
        }

        // Stage temp file in the same directory so rename/replace is atomic on the same volume.
        let tempName = ".toolbox-tmp-\(UUID().uuidString).\(resolvedOriginal.pathExtension)"
        let tempURL = parentDir.appendingPathComponent(tempName)
        do {
            try newData.write(to: tempURL, options: .atomic)
            try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: tempURL.path)
        } catch {
            try? fm.removeItem(at: tempURL)
            return .failure(.writeFailed(error.localizedDescription))
        }

        var trashedURL: URL?
        if trashBackup && fm.fileExists(atPath: resolvedOriginal.path) {
            do {
                var resultURL: NSURL?
                try fm.trashItem(at: resolvedOriginal, resultingItemURL: &resultURL)
                trashedURL = resultURL as URL?
            } catch {
                try? fm.removeItem(at: tempURL)
                return .failure(.writeFailed("Could not move original to Trash: \(error.localizedDescription)"))
            }
        }

        do {
            if let replaceAction {
                try replaceAction(resolvedOriginal, tempURL)
            } else if fm.fileExists(atPath: resolvedOriginal.path) {
                _ = try fm.replaceItemAt(resolvedOriginal, withItemAt: tempURL, backupItemName: nil, options: [])
            } else {
                try fm.moveItem(at: tempURL, to: resolvedOriginal)
            }
            return .success(OverwriteOutcome(
                writtenURL: resolvedOriginal,
                trashedBackupURL: trashedURL,
                degradedToSaveAlongside: false
            ))
        } catch {
            // Roll back: restore trashed original if possible, and remove temp file.
            if let trashedURL, !fm.fileExists(atPath: resolvedOriginal.path) {
                try? fm.moveItem(at: trashedURL, to: resolvedOriginal)
            }
            try? fm.removeItem(at: tempURL)
            return .failure(.writeFailed(error.localizedDescription))
        }
    }

    /// Writes the encoded image to `pasteboard` with its native UTType plus PNG and TIFF
    /// so paste targets receive the compact encoded representation while Clipboard Image History
    /// automatically captures it via its standard pasteboard monitor.
    @discardableResult
    static func copyToPasteboard(
        result: ImageProcessingResult,
        pasteboard: NSPasteboard = .general
    ) -> Bool {
        guard let source = CGImageSourceCreateWithData(result.outputData as CFData, nil),
              let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            return false
        }

        let item = NSPasteboardItem()
        let nativePBType = NSPasteboard.PasteboardType(result.outputUTI)
        item.setData(result.outputData, forType: nativePBType)

        if result.outputUTI != UTType.png.identifier, let pngData = ImageEncoding.encodePNG(cgImage) {
            item.setData(pngData, forType: .png)
        }
        let rep = NSBitmapImageRep(cgImage: cgImage)
        if let tiffData = rep.tiffRepresentation {
            item.setData(tiffData, forType: .tiff)
        }

        pasteboard.clearContents()
        return pasteboard.writeObjects([item])
    }
}
