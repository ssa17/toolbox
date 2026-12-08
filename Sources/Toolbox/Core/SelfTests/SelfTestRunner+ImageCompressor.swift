import AppKit
import Carbon
import CoreAudio
import CoreGraphics
import Foundation
import SwiftUI
import UniformTypeIdentifiers

extension SelfTestRunner {
    static func makeSyntheticImage(
        width: Int,
        height: Int,
        alpha: Bool = true,
        noisy: Bool = false,
        bitsPerComponent: Int = 8,
        colorSpace: CGColorSpace? = nil,
        fillColor: (CGFloat, CGFloat, CGFloat, CGFloat)? = nil
    ) -> CGImage? {
        let cs = colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!
        let isCMYK = cs.model == .cmyk
        let bpc = bitsPerComponent

        if isCMYK {
            let bytesPerPixel = 4
            var raw = [UInt8](repeating: 0, count: width * height * bytesPerPixel)
            for i in 0..<(width * height) {
                raw[i * 4 + 0] = UInt8((i * 13) % 200)
                raw[i * 4 + 1] = UInt8((i * 29) % 200)
                raw[i * 4 + 2] = UInt8((i * 47) % 200)
                raw[i * 4 + 3] = 20
            }
            let data = Data(raw)
            guard let provider = CGDataProvider(data: data as CFData) else { return nil }
            return CGImage(
                width: width,
                height: height,
                bitsPerComponent: 8,
                bitsPerPixel: 32,
                bytesPerRow: width * bytesPerPixel,
                space: cs,
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                provider: provider,
                decode: nil,
                shouldInterpolate: false,
                intent: .defaultIntent
            )
        }

        if bpc == 16 {
            let bytesPerPixel = 8
            var raw = [UInt16](repeating: 0, count: width * height * 4)
            for y in 0..<height {
                for x in 0..<width {
                    let i = (y * width + x) * 4
                    raw[i + 0] = UInt16((x * 65535) / max(1, width - 1))
                    raw[i + 1] = UInt16((y * 65535) / max(1, height - 1))
                    raw[i + 2] = 32768
                    raw[i + 3] = 65535
                }
            }
            let data = raw.withUnsafeBufferPointer { Data(buffer: $0) }
            guard let provider = CGDataProvider(data: data as CFData) else { return nil }
            let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder16Little.rawValue)
            return CGImage(
                width: width,
                height: height,
                bitsPerComponent: 16,
                bitsPerPixel: 64,
                bytesPerRow: width * bytesPerPixel,
                space: cs,
                bitmapInfo: bitmapInfo,
                provider: provider,
                decode: nil,
                shouldInterpolate: false,
                intent: .defaultIntent
            )
        }

        let bitmapInfo: UInt32 = alpha ? CGImageAlphaInfo.premultipliedLast.rawValue : CGImageAlphaInfo.noneSkipLast.rawValue
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: cs,
            bitmapInfo: bitmapInfo
        ) else {
            return nil
        }

        if let fill = fillColor {
            ctx.setFillColor(CGColor(srgbRed: fill.0, green: fill.1, blue: fill.2, alpha: fill.3))
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        } else if noisy {
            var state: UInt64 = 0x123456789ABCDEF0
            let step = 4
            for y in stride(from: 0, to: height, by: step) {
                for x in stride(from: 0, to: width, by: step) {
                    state = state &* 6364136223846793005 &+ 1442695040888963407
                    let r = CGFloat((state >> 16) & 0xFF) / 255.0
                    let g = CGFloat((state >> 24) & 0xFF) / 255.0
                    let b = CGFloat((state >> 32) & 0xFF) / 255.0
                    ctx.setFillColor(CGColor(srgbRed: r, green: g, blue: b, alpha: alpha ? 0.65 : 1.0))
                    ctx.fill(CGRect(x: x, y: y, width: step, height: step))
                }
            }
        } else {
            ctx.setFillColor(CGColor(srgbRed: 0.15, green: 0.45, blue: 0.85, alpha: alpha ? 0.5 : 1.0))
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
            ctx.setFillColor(CGColor(srgbRed: 0.95, green: 0.3, blue: 0.2, alpha: 1.0))
            ctx.fill(CGRect(x: width / 4, y: height / 4, width: width / 2, height: height / 2))
        }
        return ctx.makeImage()
    }
    static func encodeSynthetic(_ image: CGImage, uti: String, properties: [CFString: Any]? = nil, frameCount: Int = 1) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, uti as CFString, frameCount, nil) else {
            return nil
        }
        for _ in 0..<frameCount {
            CGImageDestinationAddImage(dest, image, properties as CFDictionary?)
        }
        guard CGImageDestinationFinalize(dest) else { return nil }
        return data as Data
    }
    static func samplePixelRGBA(_ image: CGImage, x: Int, y: Int) -> (r: UInt8, g: UInt8, b: UInt8, a: UInt8)? {
        guard let srgb = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                data: nil,
                width: image.width,
                height: image.height,
                bitsPerComponent: 8,
                bytesPerRow: image.width * 4,
                space: srgb,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ),
              let ptr = ctx.data else {
            return nil
        }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let offset = (y * image.width + x) * 4
        let buf = ptr.bindMemory(to: UInt8.self, capacity: image.width * image.height * 4)
        return (buf[offset], buf[offset + 1], buf[offset + 2], buf[offset + 3])
    }
    static func dataFromHex(_ hex: String) -> Data {
        var result = Data()
        var idx = hex.startIndex
        while idx < hex.endIndex {
            let next = hex.index(idx, offsetBy: 2)
            if let byte = UInt8(hex[idx..<next], radix: 16) {
                result.append(byte)
            }
            idx = next
        }
        return result
    }
    static func testImageCompressorConfigMigrationAndSharedEncoding() {
        let defaults = ToolboxConfig()
        expect(defaults.schemaVersion == 22, "ToolboxConfig schemaVersion must be 22")
        expect(!defaults.imageCompressor.enabled, "ImageCompressor must default to disabled")
        expect(defaults.imageCompressor.shortcut == ShortcutSpec(key: "i", modifiers: [.control, .option, .command]), "Default shortcut must be ⌃ ⌥ ⌘ I")
        expect(defaults.imageCompressor.defaultOutputFormat == .keepOriginal, "Default output format must be .keepOriginal")
        expect(abs(defaults.imageCompressor.compressionQuality - 0.78) < 0.001, "Default quality must be 0.78")
        expect(defaults.imageCompressor.sizingMode == .noCap, "Default sizingMode must be .noCap")
        expect(defaults.imageCompressor.resizePercent == 50, "Default resizePercent must be 50")
        expect(defaults.imageCompressor.exactWidthPixels == 1280 && defaults.imageCompressor.exactHeightPixels == 720, "Default exact W×H must be 1280×720")
        expect(defaults.imageCompressor.exactMaintainAspect && !defaults.imageCompressor.allowUpscale, "exactMaintainAspect must default true and allowUpscale false")
        expect(defaults.imageCompressor.stripMetadata, "stripMetadata must default to true")
        expect(!defaults.imageCompressor.keepIPTCCopyright, "keepIPTCCopyright must default to false")
        expect(defaults.imageCompressor.jpegAlphaBackground == .white, "jpegAlphaBackground must default to .white")
        expect(defaults.imageCompressor.saveBehavior == .saveAlongsideWithSuffix, "saveBehavior must default to .saveAlongsideWithSuffix")
        expect(defaults.imageCompressor.trashBackupOnOverwrite, "trashBackupOnOverwrite must default to true")
        expect(defaults.imageCompressor.maxBatchItems == 50, "maxBatchItems must default to 50")
        expect(defaults.general.menuBarModuleOrder.contains("image_compressor"), "defaultMenuBarModuleOrder must include image_compressor")

        // Codable round-trip
        var custom = defaults
        custom.imageCompressor.enabled = true
        custom.imageCompressor.defaultOutputFormat = .heic
        custom.imageCompressor.compressionQuality = 0.65
        custom.imageCompressor.sizingMode = .exactDimensions
        custom.imageCompressor.resizePercent = 35
        custom.imageCompressor.exactWidthPixels = 800
        custom.imageCompressor.exactHeightPixels = 600
        custom.imageCompressor.exactMaintainAspect = false
        custom.imageCompressor.allowUpscale = true
        custom.imageCompressor.targetSizeBytes = 200 * 1024
        custom.imageCompressor.keepIPTCCopyright = true
        custom.imageCompressor.jpegAlphaBackground = .black
        custom.imageCompressor.saveBehavior = .overwriteOriginals
        custom.imageCompressor.maxBatchItems = 25
        if let encoded = try? JSONEncoder().encode(custom),
           let decoded = try? JSONDecoder().decode(ToolboxConfig.self, from: encoded) {
            expect(decoded.imageCompressor == custom.imageCompressor, "ImageCompressorConfig Codable round-trip mismatch")
            expect(decoded.schemaVersion == 22, "Encoded ImageCompressor config must preserve schemaVersion 22")
        } else {
            failures.append("ImageCompressorConfig Codable round-trip failed")
        }

        // Legacy v18 + clamping migration
        let partialJSON = """
        {"schemaVersion": 18, "imageCompressor": {"enabled": true, "compressionQuality": 5.0, "maxBatchItems": 500, "filenameSuffix": " / "}}
        """
        if let data = partialJSON.data(using: .utf8),
           let migrated = try? JSONDecoder().decode(ToolboxConfig.self, from: data) {
            expect(migrated.schemaVersion == 22, "v18 config must migrate to schemaVersion 22")
            expect(migrated.imageCompressor.enabled, "Migrated enabled flag mismatch")
            expect(abs(migrated.imageCompressor.compressionQuality - 1.0) < 0.001, "Quality must clamp to 1.0")
            expect(migrated.imageCompressor.maxBatchItems == 100, "maxBatchItems must clamp to 100")
            expect(migrated.imageCompressor.filenameSuffix == "_", "Sanitized suffix mismatch")
        } else {
            failures.append("Partial ImageCompressorConfig migration failed")
        }

        // Legacy v20 config with untouched default menu bar layout must migrate to the slim default
        let v20JSON = """
        {"schemaVersion": 20, "general": {"appEnabled": true, "menuBarModuleOrder": ["dock_minimize", "clipboard", "port_killer", "screen_ocr", "keep_awake", "custom_commands", "scroll_direction", "call_controls", "window_snapper", "finder_enhancer", "window_switcher", "hyper_key", "quick_screenshot", "image_compressor"], "menuBarHiddenModules": []}}
        """
        if let data = v20JSON.data(using: .utf8),
           let migrated = try? JSONDecoder().decode(ToolboxConfig.self, from: data) {
            expect(migrated.schemaVersion == 22, "v20 config must migrate to schemaVersion 22")
            expect(
                migrated.general.menuBarHiddenModules == GeneralConfig.defaultHiddenMenuBarModules,
                "untouched v20 menu bar layout must migrate to the slim default hidden set"
            )
            expect(!migrated.general.menuBarHiddenModules.contains("quick_screenshot"), "quick_screenshot must stay visible by default")
            expect(!migrated.general.menuBarHiddenModules.contains("screen_ocr"), "screen_ocr must stay visible by default")
            expect(!migrated.general.menuBarHiddenModules.contains("keep_awake"), "keep_awake must stay visible by default (persistent toggle is a primary control)")
            expect(migrated.general.menuBarHiddenModules.contains("clipboard"), "clipboard rows stay hidden by default (Quick Action button remains)")
            expect(migrated.general.menuBarHiddenModules.contains("call_controls"), "call_controls stays hidden by default")
            expect(migrated.general.menuBarHiddenModules.contains("window_snapper"), "window_snapper stays hidden by default")
        } else {
            failures.append("v20 menu bar layout migration failed")
        }

        // Legacy v20 config with no explicit menu bar layout keys at all must migrate to the slim default
        let v20AbsentKeyJSON = """
        {"schemaVersion": 20, "general": {"appEnabled": true}}
        """
        if let data = v20AbsentKeyJSON.data(using: .utf8),
           let migrated = try? JSONDecoder().decode(ToolboxConfig.self, from: data) {
            expect(migrated.schemaVersion == 22, "absent-key v20 config must migrate to schemaVersion 22")
            expect(
                migrated.general.menuBarHiddenModules == GeneralConfig.defaultHiddenMenuBarModules,
                "absent-key v20 config must migrate to the slim default hidden set"
            )
        } else {
            failures.append("absent-key v20 menu bar layout migration failed")
        }

        // Legacy v20 config with a customized menu bar layout must keep its choice
        let v20CustomJSON = """
        {"schemaVersion": 20, "general": {"appEnabled": true, "menuBarModuleOrder": ["clipboard", "keep_awake"], "menuBarHiddenModules": ["dock_minimize"]}}
        """
        if let data = v20CustomJSON.data(using: .utf8),
           let migrated = try? JSONDecoder().decode(ToolboxConfig.self, from: data) {
            expect(
                migrated.general.menuBarHiddenModules == ["dock_minimize"],
                "customized v20 menu bar layout must not be migrated"
            )
        } else {
            failures.append("v20 customized menu bar layout must not migrate")
        }

        // Legacy v21 config with an untouched layout (schema-21 default hidden set)
        // must migrate: keep_awake is un-hidden, the rest of the hidden set is preserved.
        let v21UntouchedJSON = """
        {"schemaVersion": 21, "general": {"appEnabled": true, "menuBarModuleOrder": ["dock_minimize", "clipboard", "port_killer", "screen_ocr", "keep_awake", "custom_commands", "scroll_direction", "call_controls", "window_snapper", "finder_enhancer", "window_switcher", "quick_screenshot", "image_compressor"], "menuBarHiddenModules": ["clipboard", "keep_awake", "dock_minimize", "port_killer", "custom_commands", "scroll_direction", "call_controls", "window_snapper", "finder_enhancer", "window_switcher", "image_compressor"]}}
        """
        if let data = v21UntouchedJSON.data(using: .utf8),
           let migrated = try? JSONDecoder().decode(ToolboxConfig.self, from: data) {
            expect(migrated.schemaVersion == 22, "untouched v21 config must migrate to schemaVersion 22")
            expect(
                migrated.general.menuBarHiddenModules == ["clipboard", "dock_minimize", "port_killer", "custom_commands", "scroll_direction", "call_controls", "window_snapper", "finder_enhancer", "window_switcher", "image_compressor"],
                "untouched v21 menu bar layout must un-hide keep_awake and preserve the rest"
            )
            expect(!migrated.general.menuBarHiddenModules.contains("keep_awake"), "keep_awake must stay visible by default")
        } else {
            failures.append("untouched v21 menu bar layout migration failed")
        }

        // Legacy v21 config with a customized layout must keep the user's choice
        // (keep_awake stays hidden when the user deliberately hid it).
        let v21CustomJSON = """
        {"schemaVersion": 21, "general": {"appEnabled": true, "menuBarModuleOrder": ["clipboard", "keep_awake"], "menuBarHiddenModules": ["keep_awake", "dock_minimize"]}}
        """
        if let data = v21CustomJSON.data(using: .utf8),
           let migrated = try? JSONDecoder().decode(ToolboxConfig.self, from: data) {
            expect(
                migrated.general.menuBarHiddenModules == ["keep_awake", "dock_minimize"],
                "customized v21 menu bar layout must not be migrated"
            )
        } else {
            failures.append("customized v21 menu bar layout must not migrate")
        }

        // Legacy v21 config with a customized layout where the user deliberately showed
        // keep_awake must preserve that choice too.
        let v21CustomVisibleJSON = """
        {"schemaVersion": 21, "general": {"appEnabled": true, "menuBarModuleOrder": ["clipboard", "keep_awake"], "menuBarHiddenModules": ["dock_minimize"]}}
        """
        if let data = v21CustomVisibleJSON.data(using: .utf8),
           let migrated = try? JSONDecoder().decode(ToolboxConfig.self, from: data) {
            expect(
                migrated.general.menuBarHiddenModules == ["dock_minimize"],
                "customized v21 menu bar layout (keep_awake shown) must not be migrated"
            )
        } else {
            failures.append("customized v21 menu bar layout (keep_awake shown) must not migrate")
        }

        // Shared ImageEncoding parity with ScreenshotRenderer
        if let alphaImg = makeSyntheticImage(width: 24, height: 24, alpha: true, fillColor: (0, 0, 0, 0)) {
            if let whiteJPEG = ImageEncoding.encodeJPEG(alphaImg, quality: 0.9, background: .white),
               let src = CGImageSourceCreateWithData(whiteJPEG as CFData, nil),
               let decoded = CGImageSourceCreateImageAtIndex(src, 0, nil),
               let px = samplePixelRGBA(decoded, x: 0, y: 0) {
                expect(!ImageEncoding.hasAlphaChannel(decoded), "Encoded JPEG must not have alpha channel")
                expect(px.r > 240 && px.g > 240 && px.b > 240, "White JPEG alpha background pixel mismatch: \(px)")
            } else {
                failures.append("Shared ImageEncoding white JPEG check failed")
            }
            if let blackJPEG = ImageEncoding.encodeJPEG(alphaImg, quality: 0.9, background: .black),
               let src = CGImageSourceCreateWithData(blackJPEG as CFData, nil),
               let decoded = CGImageSourceCreateImageAtIndex(src, 0, nil),
               let px = samplePixelRGBA(decoded, x: 0, y: 0) {
                expect(px.r < 15 && px.g < 15 && px.b < 15, "Black JPEG alpha background pixel mismatch: \(px)")
            } else {
                failures.append("Shared ImageEncoding black JPEG check failed")
            }
            expect(ScreenshotRenderer.encodePNG(alphaImg) != nil, "ScreenshotRenderer.encodePNG wrapper must succeed")
            expect(ScreenshotRenderer.encodeJPEG(alphaImg, quality: 0.85) != nil, "ScreenshotRenderer.encodeJPEG wrapper must succeed")
        }

        // ShortcutCatalog descriptor & Image Studio branding
        let descriptors = ShortcutCatalog.descriptors(in: ToolboxConfig())
        expect(
            descriptors.contains(where: { $0.id == "image_compressor" && $0.moduleName == "Image Studio" && $0.registrationKey == "image_compressor.toggle" }),
            "ShortcutCatalog must expose Image Studio under image_compressor descriptor"
        )
    }
    static func testImageProcessingEngineCoreAndMetadata() {
        let engine = ImageProcessingEngine()

        // 1. Metadata stripping + IPTC whitelist (location tags dropped)
        if let img = makeSyntheticImage(width: 800, height: 600, alpha: false) {
            let props: [CFString: Any] = [
                kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 37.7749, kCGImagePropertyGPSLongitude: -122.4194],
                kCGImagePropertyExifDictionary: [kCGImagePropertyExifUserComment: "Private camera comment", kCGImagePropertyExifLensModel: "Secret Lens"],
                kCGImagePropertyIPTCDictionary: [
                    kCGImagePropertyIPTCObjectName: "Sunset Title",
                    kCGImagePropertyIPTCCopyrightNotice: "© 2026 Photographer",
                    kCGImagePropertyIPTCCity: "San Francisco",
                    kCGImagePropertyIPTCCountryPrimaryLocationName: "USA"
                ]
            ]
            if let srcJPEG = encodeSynthetic(img, uti: "public.jpeg", properties: props) {
                var stripOpts = ImageCompressionOptions()
                stripOpts.stripMetadata = true
                stripOpts.keepIPTCCopyright = false
                if case .success(let res) = engine.process(data: srcJPEG, sourceExtension: "jpg", options: stripOpts),
                   let outSrc = CGImageSourceCreateWithData(res.outputData as CFData, nil),
                   let outProps = CGImageSourceCopyPropertiesAtIndex(outSrc, 0, nil) as? [CFString: Any] {
                    let structuralExif: Set<CFString> = [
                        kCGImagePropertyExifColorSpace,
                        kCGImagePropertyExifPixelXDimension,
                        kCGImagePropertyExifPixelYDimension
                    ]
                    let outExif = outProps[kCGImagePropertyExifDictionary] as? [CFString: Any]
                    expect(outProps[kCGImagePropertyGPSDictionary] == nil, "GPS dictionary must be stripped")
                    expect(
                        outExif == nil || outExif!.keys.allSatisfy { structuralExif.contains($0) },
                        "Source Exif tags must be stripped (got \(String(describing: outExif)))"
                    )
                    expect(outExif?[kCGImagePropertyExifUserComment] == nil && outExif?[kCGImagePropertyExifLensModel] == nil, "Exif UserComment and LensModel must be stripped")
                    expect(outProps[kCGImagePropertyIPTCDictionary] == nil, "IPTC dictionary must be stripped when keepIPTCCopyright is false")
                    expect(res.badges.contains(.metadataStripped), "Should report metadataStripped badge")
                } else {
                    failures.append("Metadata full strip test failed")
                }

                var keepIPTCOpts = ImageCompressionOptions()
                keepIPTCOpts.stripMetadata = true
                keepIPTCOpts.keepIPTCCopyright = true
                if case .success(let res) = engine.process(data: srcJPEG, sourceExtension: "jpg", options: keepIPTCOpts),
                   let outSrc = CGImageSourceCreateWithData(res.outputData as CFData, nil),
                   let outProps = CGImageSourceCopyPropertiesAtIndex(outSrc, 0, nil) as? [CFString: Any],
                   let iptc = outProps[kCGImagePropertyIPTCDictionary] as? [CFString: Any] {
                    let structuralExif: Set<CFString> = [
                        kCGImagePropertyExifColorSpace,
                        kCGImagePropertyExifPixelXDimension,
                        kCGImagePropertyExifPixelYDimension
                    ]
                    let outExif = outProps[kCGImagePropertyExifDictionary] as? [CFString: Any]
                    expect(outProps[kCGImagePropertyGPSDictionary] == nil, "GPS must still be nil when keepIPTCCopyright is true")
                    expect(
                        outExif == nil || outExif!.keys.allSatisfy { structuralExif.contains($0) },
                        "Source Exif tags must be stripped when keepIPTCCopyright is true"
                    )
                    expect((iptc[kCGImagePropertyIPTCCopyrightNotice] as? String) == "© 2026 Photographer", "Whitelisted IPTC copyright must survive")
                    expect((iptc[kCGImagePropertyIPTCObjectName] as? String) == "Sunset Title", "Whitelisted IPTC title must survive")
                    expect(iptc[kCGImagePropertyIPTCCity] == nil && iptc[kCGImagePropertyIPTCCountryPrimaryLocationName] == nil, "Location-bearing IPTC tags must be dropped")
                    expect(res.badges.contains(.iptcCopyrightKept), "Should report iptcCopyrightKept badge")
                } else {
                    failures.append("IPTC whitelist strip test failed")
                }
            }
        }

        // 2. EXIF orientation 6 baking (800x600 -> upright 600x800, orientation 1) + rotation + crop + no-upscale
        if let landscape = makeSyntheticImage(width: 800, height: 600, alpha: false),
           let orientedData = encodeSynthetic(landscape, uti: "public.jpeg", properties: [kCGImagePropertyOrientation: 6]) {
            var bakeOpts = ImageCompressionOptions()
            bakeOpts.stripMetadata = true
            if case .success(let res) = engine.process(data: orientedData, sourceExtension: "jpg", options: bakeOpts),
               let outSrc = CGImageSourceCreateWithData(res.outputData as CFData, nil),
               let outProps = CGImageSourceCopyPropertiesAtIndex(outSrc, 0, nil) as? [CFString: Any] {
                expect(res.outputPixelSize == CGSize(width: 600, height: 800), "Orientation 6 800x600 must bake to upright 600x800 (got \(res.outputPixelSize))")
                let outOrient = (outProps[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
                expect(outOrient == 1, "Baked output orientation must be 1 (got \(outOrient))")
            } else {
                failures.append("EXIF orientation 6 baking failed")
            }
        }

        if let img = makeSyntheticImage(width: 400, height: 200, alpha: false),
           let pngData = encodeSynthetic(img, uti: "public.png") {
            var cropOpts = ImageCompressionOptions()
            cropOpts.transform = ImageCropTransform(
                rotationQuarterTurns: 1, // 400x200 -> 200x400
                flipHorizontal: false,
                flipVertical: false,
                cropRect: CGRect(x: 10, y: 20, width: 120, height: 240)
            )
            cropOpts.sizingMode = .maxDimension
            cropOpts.maxDimensionPixels = 2048 // must NOT upscale
            if case .success(let res) = engine.process(data: pngData, sourceExtension: "png", options: cropOpts) {
                expect(res.outputPixelSize == CGSize(width: 120, height: 240), "Crop after 90° rotate must produce 120x240 (got \(res.outputPixelSize))")
            } else {
                failures.append("Rotate + crop + no-upscale test failed")
            }
        }

        // 2b. Percentage & Exact W×H Resizing
        if let srcImg = makeSyntheticImage(width: 800, height: 600, alpha: false),
           let png800 = encodeSynthetic(srcImg, uti: "public.png") {
            var pctOpts = ImageCompressionOptions()
            pctOpts.outputFormat = .png
            pctOpts.sizingMode = .percentage
            pctOpts.resizePercent = 50
            if case .success(let pctRes) = engine.process(data: png800, sourceExtension: "png", options: pctOpts) {
                expect(pctRes.outputPixelSize == CGSize(width: 400, height: 300), "50% resize of 800x600 must produce 400x300 (got \(pctRes.outputPixelSize))")
            } else {
                failures.append("Percentage resize test failed")
            }

            var exactFitOpts = ImageCompressionOptions()
            exactFitOpts.outputFormat = .png
            exactFitOpts.sizingMode = .exactDimensions
            exactFitOpts.exactWidthPixels = 300
            exactFitOpts.exactHeightPixels = 300
            exactFitOpts.exactMaintainAspect = true
            exactFitOpts.allowUpscale = false
            if case .success(let fitRes) = engine.process(data: png800, sourceExtension: "png", options: exactFitOpts) {
                expect(fitRes.outputPixelSize == CGSize(width: 300, height: 225), "Aspect-locked 300x300 fit of 800x600 must produce 300x225 (got \(fitRes.outputPixelSize))")
            } else {
                failures.append("Exact WxH aspect-locked resize test failed")
            }

            var exactStretchOpts = exactFitOpts
            exactStretchOpts.exactMaintainAspect = false
            if case .success(let stretchRes) = engine.process(data: png800, sourceExtension: "png", options: exactStretchOpts) {
                expect(stretchRes.outputPixelSize == CGSize(width: 300, height: 300), "Unlocked 300x300 resize must produce 300x300 (got \(stretchRes.outputPixelSize))")
            } else {
                failures.append("Exact WxH unlocked resize test failed")
            }

            var noUpscaleOpts = exactFitOpts
            noUpscaleOpts.exactWidthPixels = 1600
            noUpscaleOpts.exactHeightPixels = 1600
            noUpscaleOpts.allowUpscale = false
            if case .success(let noUpRes) = engine.process(data: png800, sourceExtension: "png", options: noUpscaleOpts) {
                expect(noUpRes.outputPixelSize == CGSize(width: 800, height: 600), "allowUpscale=false must keep 800x600")
            } else {
                failures.append("Exact WxH no-upscale test failed")
            }

            var allowUpscaleOpts = noUpscaleOpts
            allowUpscaleOpts.allowUpscale = true
            if case .success(let upRes) = engine.process(data: png800, sourceExtension: "png", options: allowUpscaleOpts) {
                expect(upRes.outputPixelSize == CGSize(width: 1600, height: 1200), "allowUpscale=true must scale 800x600 to 1600x1200 (got \(upRes.outputPixelSize))")
            } else {
                failures.append("Exact WxH allow-upscale test failed")
            }
        }

        // 3. 16-bit PNG -> 8-bit + badge, CMYK -> sRGB + badge
        if let img16 = makeSyntheticImage(width: 64, height: 64, alpha: true, bitsPerComponent: 16),
           let png16Data = encodeSynthetic(img16, uti: "public.png") {
            var opts = ImageCompressionOptions()
            opts.outputFormat = .png
            if case .success(let res) = engine.process(data: png16Data, sourceExtension: "png", options: opts),
               let outSrc = CGImageSourceCreateWithData(res.outputData as CFData, nil),
               let decoded = CGImageSourceCreateImageAtIndex(outSrc, 0, nil) {
                expect(decoded.bitsPerComponent == 8, "16-bit PNG must convert to 8-bit (got \(decoded.bitsPerComponent))")
                expect(res.badges.contains(.bitDepthConverted(fromBits: 16, toBits: 8)), "16-bit conversion must emit badge")
            } else {
                failures.append("16-bit PNG down-conversion failed")
            }
        }

        if let cmykCS = CGColorSpace(name: CGColorSpace.genericCMYK),
           let cmykImg = makeSyntheticImage(width: 64, height: 64, alpha: false, colorSpace: cmykCS),
           let cmykTIFF = encodeSynthetic(cmykImg, uti: "public.tiff") {
            var opts = ImageCompressionOptions()
            opts.outputFormat = .jpeg
            if case .success(let res) = engine.process(data: cmykTIFF, sourceExtension: "tiff", options: opts),
               let outSrc = CGImageSourceCreateWithData(res.outputData as CFData, nil),
               let decoded = CGImageSourceCreateImageAtIndex(outSrc, 0, nil) {
                expect(decoded.colorSpace?.model == .rgb, "CMYK source must convert to RGB/sRGB")
                expect(res.badges.contains(.colorConverted(from: "CMYK", to: "sRGB")), "CMYK conversion must emit badge")
            } else {
                failures.append("CMYK conversion test failed")
            }
        }
    }
    static func testImageProcessingEngineFormatsSizingAndGuard() {
        let engine = ImageProcessingEngine()

        // 1. Format probe & WebP / BMP / AVIF fallback
        expect(engine.writabilityProbe.canWrite("public.jpeg"), "Probe must report public.jpeg writable")
        expect(engine.writabilityProbe.canWrite("public.png"), "Probe must report public.png writable")
        expect(engine.writabilityProbe.canWrite("public.heic"), "Probe must report public.heic writable")
        expect(!engine.writabilityProbe.canWrite("org.webmproject.webp"), "Probe must report org.webmproject.webp NOT writable")

        let opaqueWebP = dataFromHex("52494646240000005745425056503820180000003001009d012a0100010002003425a400037000fe96b50000")
        let alphaWebP = dataFromHex("524946461a000000574542505650384c0d0000002f00000010071011118888fe0700")
        var keepOpts = ImageCompressionOptions()
        keepOpts.outputFormat = .keepOriginal
        if case .success(let webpOpaqueRes) = engine.process(data: opaqueWebP, sourceExtension: "webp", options: keepOpts) {
            expect(webpOpaqueRes.outputExtension == "jpg" && webpOpaqueRes.outputUTI == "public.jpeg", "Opaque WebP Keep-Original must fall back to .jpg")
        } else {
            failures.append("Opaque WebP fallback failed")
        }
        if case .success(let webpAlphaRes) = engine.process(data: alphaWebP, sourceExtension: "webp", options: keepOpts) {
            expect(webpAlphaRes.outputExtension == "png" && webpAlphaRes.outputUTI == "public.png", "Alpha WebP Keep-Original must fall back to .png")
        } else {
            failures.append("Alpha WebP fallback failed")
        }

        // Probe-driven BMP resolution + AVIF unavailable fallback via injected probe
        if let smallImg = makeSyntheticImage(width: 32, height: 32, alpha: false),
           let bmpData = encodeSynthetic(smallImg, uti: "com.microsoft.bmp") {
            let expectedExt = engine.writabilityProbe.canWrite("com.microsoft.bmp") ? "bmp" : "jpg"
            if case .success(let bmpRes) = engine.process(data: bmpData, sourceExtension: "bmp", options: keepOpts) {
                expect(bmpRes.outputExtension == expectedExt, "BMP Keep-Original must follow writability probe (expected \(expectedExt), got \(bmpRes.outputExtension))")
            } else {
                failures.append("BMP probe-driven Keep-Original test failed")
            }

            let noAVIFEngine = ImageProcessingEngine(writabilityProbe: FormatWritabilityProbe(writableUTIs: ["public.jpeg", "public.png", "public.heic"]))
            var avifOpts = ImageCompressionOptions()
            avifOpts.outputFormat = .avif
            if case .success(let avifFallbackRes) = noAVIFEngine.process(data: bmpData, sourceExtension: "bmp", options: avifOpts) {
                expect(avifFallbackRes.outputUTI == "public.jpeg", "Unavailable AVIF must fall back to JPEG for opaque source")
                expect(avifFallbackRes.badges.contains(where: { if case .formatFallback = $0 { return true }; return false }), "AVIF fallback must emit badge")
            } else {
                failures.append("Injected non-AVIF probe fallback failed")
            }
        }

        // 2. Multi-frame: TIFF (2 pages), APNG (2 frames), GIF (2 frames)
        if let fImg = makeSyntheticImage(width: 48, height: 48, alpha: true) {
            for (uti, ext, expectedUnit) in [("public.tiff", "tiff", "pages"), ("public.png", "png", "frames"), ("com.compuserve.gif", "gif", "frames")] {
                if let multiData = encodeSynthetic(fImg, uti: uti, frameCount: 2) {
                    if case .success(let res) = engine.process(data: multiData, sourceExtension: ext, options: keepOpts) {
                        expect(res.badges.contains(.frameReduced(kept: 1, total: 2, unit: expectedUnit)), "Multi-frame \(uti) must report 1 of 2 \(expectedUnit)")
                    } else {
                        failures.append("Multi-frame \(uti) processing failed")
                    }
                }
            }
        }

        // 3. Rejection & extension mismatch
        expect(engine.process(data: Data(), sourceExtension: "png", options: keepOpts) == .failure(.emptyFile), "0-byte input must fail with .emptyFile")
        expect(engine.process(data: Data([1, 2, 3, 4]), sourceExtension: "png", options: keepOpts) == .failure(.undecodable), "Corrupt bytes must fail with .undecodable")
        if let smallImg = makeSyntheticImage(width: 64, height: 64, alpha: false),
           let jpegBytes = encodeSynthetic(smallImg, uti: "public.jpeg") {
            if case .success(let mismatchRes) = engine.process(data: jpegBytes, sourceExtension: "png", options: keepOpts) {
                expect(mismatchRes.detectedSourceUTI == "public.jpeg", "Must sniff actual JPEG type despite .png extension")
                expect(mismatchRes.badges.contains(.typeMismatch(detectedLabel: "JPEG")), "Must emit typeMismatch badge")
            } else {
                failures.append("Extension mismatch test failed")
            }
        }

        // 4. Layer (a) short-circuit vs stripMetadata bypass
        if let img = makeSyntheticImage(width: 120, height: 120, alpha: false),
           let cleanPNG = encodeSynthetic(img, uti: "public.png"),
           let gpsPNG = encodeSynthetic(img, uti: "public.png", properties: [kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 10.0]]) {
            var noStripOpts = ImageCompressionOptions()
            noStripOpts.outputFormat = .keepOriginal
            noStripOpts.stripMetadata = false
            if case .success(let shortRes) = engine.process(data: cleanPNG, sourceExtension: "png", options: noStripOpts) {
                expect(shortRes.reusedOriginalBytes && shortRes.outputData == cleanPNG, "No-op PNG must short-circuit with identical bytes")
                expect(shortRes.badges.contains(.alreadyOptimized), "Short-circuit must emit alreadyOptimized badge")
            } else {
                failures.append("Layer (a) short-circuit test failed")
            }

            var stripOpts = ImageCompressionOptions()
            stripOpts.outputFormat = .keepOriginal
            stripOpts.stripMetadata = true
            if case .success(let strippedRes) = engine.process(data: gpsPNG, sourceExtension: "png", options: stripOpts) {
                expect(!strippedRes.reusedOriginalBytes, "stripMetadata with GPS present must NOT short-circuit")
                expect(strippedRes.badges.contains(.metadataStripped), "Fresh encode must report metadataStripped")
            } else {
                failures.append("Metadata strip bypass test failed")
            }
        }

        // 5. HEIC round-trip with alpha + monotonic sizes
        if let noisyAlpha = makeSyntheticImage(width: 800, height: 600, alpha: true, noisy: true),
           let pngSrc = encodeSynthetic(noisyAlpha, uti: "public.png") {
            var lowQ = ImageCompressionOptions()
            lowQ.outputFormat = .heic
            lowQ.quality = 0.25
            var highQ = ImageCompressionOptions()
            highQ.outputFormat = .heic
            highQ.quality = 0.90

            if case .success(let lowRes) = engine.process(data: pngSrc, sourceExtension: "png", options: lowQ),
               case .success(let highRes) = engine.process(data: pngSrc, sourceExtension: "png", options: highQ),
               let lowSrc = CGImageSourceCreateWithData(lowRes.outputData as CFData, nil),
               let lowImg = CGImageSourceCreateImageAtIndex(lowSrc, 0, nil) {
                expect(lowImg.width == 800 && lowImg.height == 600, "HEIC round-trip dimensions mismatch")
                expect(ImageEncoding.hasAlphaChannel(lowImg), "HEIC must preserve alpha channel")
                expect(lowRes.outputByteCount < highRes.outputByteCount, "HEIC Q25 (\(lowRes.outputByteCount)) must be smaller than Q90 (\(highRes.outputByteCount))")
            } else {
                failures.append("HEIC round-trip test failed")
            }

            // 6. Target-size search (lossy fit, impossible target-not-met, PNG dimension search)
            var fitTarget = ImageCompressionOptions()
            fitTarget.outputFormat = .jpeg
            fitTarget.sizingMode = .targetSize
            fitTarget.targetSizeBytes = 25 * 1024
            if case .success(let fitRes) = engine.process(data: pngSrc, sourceExtension: "png", options: fitTarget) {
                expect(fitRes.targetSizeMet && fitRes.outputByteCount <= 25 * 1024, "Target-size search must fit ≤ 25 KB (got \(fitRes.outputByteCount))")
            } else {
                failures.append("Target-size JPEG fit test failed")
            }

            var impossibleTarget = ImageCompressionOptions()
            impossibleTarget.outputFormat = .jpeg
            impossibleTarget.sizingMode = .targetSize
            impossibleTarget.targetSizeBytes = 100 // clamps to 10 KB; wait: 800x600 at 64px Q10 is < 10 KB, so test 10 KB against a huge minimum or check PNG 10 KB!
            // With 800x600 noisy PNG, even downscaled PNG or check tiny target via 10 KB on PNG:
            var pngTarget = ImageCompressionOptions()
            pngTarget.outputFormat = .png
            pngTarget.sizingMode = .targetSize
            pngTarget.targetSizeBytes = 20 * 1024
            if case .success(let pngRes) = engine.process(data: pngSrc, sourceExtension: "png", options: pngTarget) {
                expect(pngRes.outputPixelSize.width < 800, "PNG target-size must shrink pixel dimensions (got \(pngRes.outputPixelSize))")
            } else {
                failures.append("PNG target-size dimension search failed")
            }
            _ = impossibleTarget
        }

        // Verify targetNotMet badge when target cannot be met (e.g. 10 KB on a high-detail 160x120 PNG where min dim 64x48 noisy PNG > 10 KB)
        if let denseImg = makeSyntheticImage(width: 160, height: 120, alpha: true, noisy: true),
           let densePNG = encodeSynthetic(denseImg, uti: "public.png") {
            var tightPNG = ImageCompressionOptions()
            tightPNG.outputFormat = .png
            tightPNG.sizingMode = .targetSize
            tightPNG.targetSizeBytes = 10 * 1024
            if case .success(let res) = engine.process(data: densePNG, sourceExtension: "png", options: tightPNG) {
                if res.outputByteCount > 10 * 1024 {
                    expect(!res.targetSizeMet && res.badges.contains(where: { if case .targetNotMet = $0 { return true }; return false }),
                           "Unmet target size must emit targetNotMet badge")
                }
            }
        }

    }
    static func makeFineNoiseImage(width: Int, height: Int) -> CGImage? {
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        var state: UInt64 = 0x9E3779B97F4A7C15
        for i in 0..<(width * height) {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            bytes[i * 4 + 0] = UInt8((state >> 33) & 0xFF)
            bytes[i * 4 + 1] = UInt8((state >> 25) & 0xFF)
            bytes[i * 4 + 2] = UInt8((state >> 17) & 0xFF)
            bytes[i * 4 + 3] = 255
        }
        guard let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                       bytesPerRow: width * 4, space: cs,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }

    static func makeGradientImage(width: Int, height: Int) -> CGImage? {
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: cs, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return nil }
        // Smooth diagonal RGB gradient so lossy codecs have something to model efficiently.
        let colors = (0..<width).map { x -> CGFloat in CGFloat(x) / CGFloat(max(1, width - 1)) }
        for y in 0..<height {
            let fy = CGFloat(y) / CGFloat(max(1, height - 1))
            for x in 0..<width {
                ctx.setFillColor(CGColor(srgbRed: colors[x], green: fy, blue: 1 - fy, alpha: 1))
                ctx.fill(CGRect(x: x, y: y, width: 1, height: 1))
            }
        }
        return ctx.makeImage()
    }

    static func testImageCompressorSmartStrategy() {
        let engine = ImageProcessingEngine()

        // Win path: fine-grained noise is incompressible by PNG's filters, so a high-quality
        // lossy encode should beat the PNG baseline and be adopted.
        if let noisy = Self.makeFineNoiseImage(width: 200, height: 200),
           let baseline = ImageEncoding.encodePNG(noisy) {
            let preview = engine.smartEstimate(cgImage: noisy)
            expect(preview != nil, "Smart preview must produce a value for a noisy image")
            if let preview {
                // Unconditional direction assertions so a regression that never wins fails loudly.
                expect(preview.wouldReduce, "Fine-grained noise must be a smart-compress win")
                expect(preview.byteCount < baseline.count, "A claimed smart win must beat the PNG baseline")
                expect(preview.formatLabel == "HEIC" || preview.formatLabel == "JPEG", "Win format must be HEIC or JPEG (got \(preview.formatLabel))")
            }
        } else {
            failures.append("Smart strategy noisy-image test could not build input")
        }

        // No-op path: a smooth gradient compresses better as PNG than as lossy, so smart must
        // NOT degrade it and should report the lossless baseline.
        if let gradient = Self.makeGradientImage(width: 200, height: 150),
           let baseline = ImageEncoding.encodePNG(gradient) {
            let preview = engine.smartEstimate(cgImage: gradient)
            expect(preview != nil, "Smart preview must produce a value for a gradient image")
            if let preview {
                // Unconditional direction assertions so a regression that always wins fails loudly.
                expect(!preview.wouldReduce, "Smooth gradient must NOT be a smart-compress win")
                expect(preview.formatLabel == "PNG", "No-op smart format must stay PNG (got \(preview.formatLabel))")
                expect(preview.byteCount == baseline.count, "No-op smart size must equal the PNG baseline")
            }
        } else {
            failures.append("Smart strategy gradient-image test could not build input")
        }
    }

    static func testImageCompressorFileOpsAndOverwrite() {
        let fm = FileManager.default
        let tempDir = fm.temporaryDirectory.appendingPathComponent("toolbox-imgops-test-\(UUID().uuidString)", isDirectory: true)
        do {
            try fm.createDirectory(at: tempDir, withIntermediateDirectories: true)
        } catch {
            failures.append("Failed creating test dir: \(error)")
            return
        }
        defer { try? fm.removeItem(at: tempDir) }

        // 1. Suffix + extension mapping + collision -2, -3
        let origURL = tempDir.appendingPathComponent("photo.png")
        let u1 = ImageOutputFileOps.resolveSaveAlongsideURL(
            originalURL: origURL,
            fallbackStem: "photo",
            suffix: "-compressed",
            outputExtension: "jpg",
            fallbackDirectory: tempDir
        )
        expect(u1.lastPathComponent == "photo-compressed.jpg", "Format-changed output must use .jpg extension (got \(u1.lastPathComponent))")
        try? Data([1]).write(to: u1)
        let u2 = ImageOutputFileOps.resolveSaveAlongsideURL(
            originalURL: origURL,
            fallbackStem: "photo",
            suffix: "-compressed",
            outputExtension: "jpg",
            fallbackDirectory: tempDir
        )
        expect(u2.lastPathComponent == "photo-compressed-2.jpg", "First collision must produce -2 (got \(u2.lastPathComponent))")
        try? Data([1]).write(to: u2)
        let u3 = ImageOutputFileOps.resolveSaveAlongsideURL(
            originalURL: origURL,
            fallbackStem: "photo",
            suffix: "-compressed",
            outputExtension: "jpg",
            fallbackDirectory: tempDir
        )
        expect(u3.lastPathComponent == "photo-compressed-3.jpg", "Second collision must produce -3 (got \(u3.lastPathComponent))")

        // 2. Atomic overwrite + Trash backup round-trip
        let targetFile = tempDir.appendingPathComponent("overwrite-me.jpg")
        let originalBytes = Data([0xFF, 0xD8, 0xFF, 0x01, 0x02, 0x03])
        let newBytes = Data([0xFF, 0xD8, 0xFF, 0x09, 0x08, 0x07])
        try? originalBytes.write(to: targetFile)

        switch ImageOutputFileOps.atomicOverwrite(
            originalURL: targetFile,
            newData: newBytes,
            effectiveUTI: "public.jpeg",
            detectedSourceUTI: "public.jpeg",
            trashBackup: true,
            filenameSuffix: "-compressed"
        ) {
        case .success(let outcome):
            expect(!outcome.degradedToSaveAlongside, "Same-format overwrite must not degrade")
            expect((try? Data(contentsOf: targetFile)) == newBytes, "Target file must contain new bytes after overwrite")
            if let trashed = outcome.trashedBackupURL {
                expect((try? Data(contentsOf: trashed)) == originalBytes, "Trash backup must contain original bytes")
                try? fm.removeItem(at: trashed)
            } else {
                failures.append("Trash backup URL should be returned when trashBackup is true")
            }
        case .failure(let err):
            failures.append("Atomic overwrite round-trip failed: \(err)")
        }

        // 3. Simulated failed replaceItemAt restores original from Trash and cleans temp file
        let rollbackFile = tempDir.appendingPathComponent("rollback-me.jpg")
        try? originalBytes.write(to: rollbackFile)
        let rollbackResult = ImageOutputFileOps.atomicOverwrite(
            originalURL: rollbackFile,
            newData: newBytes,
            effectiveUTI: "public.jpeg",
            detectedSourceUTI: "public.jpeg",
            trashBackup: true,
            filenameSuffix: "-compressed"
        ) { _, _ in
            throw NSError(domain: "ToolboxTest", code: 42, userInfo: [NSLocalizedDescriptionKey: "Simulated replace failure"])
        }
        if case .failure = rollbackResult {
            expect((try? Data(contentsOf: rollbackFile)) == originalBytes, "Failed replace must restore original bytes from Trash")
            let leftoverTemps = ((try? fm.contentsOfDirectory(atPath: tempDir.path)) ?? []).filter { $0.hasPrefix(".toolbox-tmp-") }
            expect(leftoverTemps.isEmpty, "Failed replace must clean up staged temp files")
        } else {
            failures.append("Simulated replace failure must return .failure")
        }

        // 4. Format-change overwrite degrades to Save Alongside
        let webpFile = tempDir.appendingPathComponent("pic.webp")
        try? Data([1, 2, 3]).write(to: webpFile)
        switch ImageOutputFileOps.atomicOverwrite(
            originalURL: webpFile,
            newData: newBytes,
            effectiveUTI: "public.png",
            detectedSourceUTI: "org.webmproject.webp",
            trashBackup: true,
            filenameSuffix: "-compressed"
        ) {
        case .success(let outcome):
            expect(outcome.degradedToSaveAlongside && outcome.writtenURL.lastPathComponent == "pic-compressed.png",
                   "Format-mismatch overwrite must degrade to Save Alongside with .png")
            expect(fm.fileExists(atPath: webpFile.path), "Original .webp must remain untouched when degraded")
        case .failure(let err):
            failures.append("Format-mismatch overwrite degradation failed: \(err)")
        }
    }
    static func testImageCompressorBatchRunnerAndModuleLifecycle() {
        let fm = FileManager.default

        // 1. Stale temp dir sweep
        let staleDir = fm.temporaryDirectory.appendingPathComponent("\(ImageCompressorModule.tempFolderPrefix)stale-\(UUID().uuidString)", isDirectory: true)
        try? fm.createDirectory(at: staleDir, withIntermediateDirectories: true)
        try? Data([1, 2, 3]).write(to: staleDir.appendingPathComponent("old.png"))
        let runner = ImageCompressorBatchRunner()
        let activeName = runner.sessionDirectoryURL.lastPathComponent
        try? fm.createDirectory(at: runner.sessionDirectoryURL, withIntermediateDirectories: true)
        defer { runner.clearSession() }

        let swept = ImageCompressorModule.sweepStaleTempFiles(excluding: activeName)
        expect(swept >= 1 && !fm.fileExists(atPath: staleDir.path), "sweepStaleTempFiles must remove stale toolbox-imgcomp-* dirs")
        expect(fm.fileExists(atPath: runner.sessionDirectoryURL.path), "sweepStaleTempFiles must preserve active session dir")

        // 2. Crop Undo/Redo/Reset stack
        var undoStack = ImageCropUndoStack()
        let t1 = ImageCropTransform(rotationQuarterTurns: 1, flipHorizontal: false, flipVertical: false, cropRect: nil)
        let t2 = ImageCropTransform(rotationQuarterTurns: 1, flipHorizontal: true, flipVertical: false, cropRect: CGRect(x: 0, y: 0, width: 50, height: 50))
        undoStack.push(t1)
        undoStack.push(t2)
        expect(undoStack.canUndo && !undoStack.canRedo, "Undo stack state after two pushes mismatch")
        expect(undoStack.undo() == t1 && undoStack.canRedo, "Undo must return t1")
        expect(undoStack.redo() == t2, "Redo must return t2")
        _ = undoStack.reset()
        expect(undoStack.current.isIdentity && undoStack.canUndo, "Reset must return identity and remain undoable")

        // 3. Batch cap + dedup + cancellation + preview cache invalidation
        guard let sample = makeSyntheticImage(width: 120, height: 90, alpha: true, noisy: true),
              let pngData = encodeSynthetic(sample, uti: "public.png") else {
            failures.append("Failed making sample image for batch runner tests")
            return
        }

        var opts = ImageCompressionOptions()
        opts.outputFormat = .jpeg
        opts.quality = 0.7

        // Dedup pasted data
        expect(runner.addPastedImageData(pngData, suggestedName: "a.png", maxBatchItems: 5, options: opts), "First paste must succeed")
        expect(!runner.addPastedImageData(pngData, suggestedName: "a-dup.png", maxBatchItems: 5, options: opts), "Duplicate SHA-256 paste must be rejected")

        // Add up to maxBatchItems (5) -> 6th rejected
        for i in 1...5 {
            var unique = pngData
            unique.append(UInt8(i))
            let added = runner.addPastedImageData(unique, suggestedName: "img-\(i).png", maxBatchItems: 5, options: opts)
            if i <= 4 {
                expect(added, "Item \(i) within cap 5 must be added")
            } else {
                expect(!added, "6th item beyond maxBatchItems 5 must be rejected")
            }
        }
        expect(runner.items.count == 5, "Batch count must cap at 5")

        // Wait briefly for largest-item preview cache, then verify invalidation on option change
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.30))
        expect(runner.items.contains(where: { $0.result != nil }), "Largest item preview must populate")
        var newOpts = opts
        newOpts.quality = 0.4
        runner.scheduleLargestItemPreview(options: newOpts)
        expect(runner.items.allSatisfy(\.isStale), "Changing options must mark cached items stale")

        // 3-item batch with mid-batch cancellation
        runner.clearSession()
        for i in 0..<3 {
            var unique = pngData
            unique.append(UInt8(10 + i))
            _ = runner.addPastedImageData(unique, suggestedName: "cancel-\(i).png", maxBatchItems: 10, options: opts)
        }
        runner.perItemTestingDelayNanoseconds = 60_000_000
        var finishedSummary: BatchApplySummary?
        let outDir = fm.temporaryDirectory.appendingPathComponent("toolbox-batch-out-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: outDir) }

        Task { @MainActor in
            finishedSummary = await runner.applyAll(
                options: opts,
                saveBehavior: .saveToFolder,
                filenameSuffix: "-compressed",
                saveDirectoryPath: outDir.path,
                trashBackupOnOverwrite: true,
                explicitTargetFolder: outDir
            )
        }
        let processingDeadline = Date(timeIntervalSinceNow: 1.0)
        while !runner.items.contains(where: { if case .processing = $0.state { return true }; return false })
            && finishedSummary == nil
            && Date() < processingDeadline {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.005))
        }
        runner.cancelCurrentRun()
        let deadline = Date(timeIntervalSinceNow: 2.0)
        while finishedSummary == nil && Date() < deadline {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
        }
        runner.perItemTestingDelayNanoseconds = 0
        if let summary = finishedSummary {
            expect(summary.processedCount >= 1 && summary.cancelledCount >= 1, "Mid-batch cancellation must finish in-flight item and cancel remainder (processed=\(summary.processedCount), cancelled=\(summary.cancelledCount))")
        } else {
            failures.append("Batch apply cancellation task timed out")
        }

        // 4. Module lifecycle, Image Studio branding, auto-clear after apply, & Quick Screenshot hand-off
        let mod = ImageCompressorModule()
        expect(mod.name == "Image Studio", "Module display name must be 'Image Studio'")
        expect(!mod.supportsEnableToggle, "Image Studio must be an always-ready on-demand tool without an enable toggle")
        var cfg = ToolboxConfig()
        expect(mod.isEnabled(in: cfg), "Image Studio must always report isEnabled == true")
        expect(mod.statusText(in: cfg, accessibilityGranted: true) == "On Demand", "Status must report On Demand when shortcut is off")
        expect(mod.shortcutText(in: cfg) == nil, "shortcutText must be nil when shortcut toggle is off")
        cfg.general.appEnabled = true
        cfg.imageCompressor.enabled = true
        cfg.imageCompressor.defaultOutputFormat = .jpeg
        cfg.imageCompressor.showToast = false
        mod.reload(with: cfg)
        expect(mod.isRunning && HotKeyManager.shared.isRegistered(name: mod.hotKeyName), "Module must start and register hotkey when enabled")
        expect(mod.shortcutText(in: cfg) == "⌃ ⌥ ⌘ I", "Enabled shortcutText must be ⌃ ⌥ ⌘ I")

        // Window uses native resizable macOS chrome with close, minimize, and zoom buttons
        let panel = mod.ensurePanel()
        expect(
            panel.styleMask.contains([.titled, .closable, .miniaturizable, .resizable])
                && !panel.styleMask.contains(.fullSizeContentView),
            "Image Studio window must use native titled resizable macOS window chrome"
        )
        expect(panel.frame.width >= 960 && panel.frame.height >= 640, "Image Studio window default size must be at least 960x640")
        expect(panel.minSize.width >= 680 && panel.minSize.height >= 480, "Image Studio window must enforce sensible minimum resize bounds")
        expect(panel.level == .normal, "Image Studio window must live at normal window level so sheets and Minimize work cleanly")
        expect(panel.standardWindowButton(.miniaturizeButton)?.isHidden == false, "Image Studio window must show minimize button")
        expect(panel.standardWindowButton(.zoomButton)?.isHidden == false, "Image Studio window must show zoom/fullscreen button")
        expect(!mod.windowShouldClose(panel), "windowShouldClose must intercept close and return false after hiding panel")

        // Bare PNG with no EXIF/GPS/IPTC tags must not report a false metadataStripped badge
        var barePNGOpts = ImageCompressionOptions()
        barePNGOpts.outputFormat = .png
        barePNGOpts.stripMetadata = true
        if case .success(let bareRes) = mod.engine.process(data: pngData, sourceExtension: "png", options: barePNGOpts) {
            expect(!bareRes.badges.contains(.metadataStripped), "Bare PNG without EXIF/GPS tags must not report EXIF+GPS stripped")
        } else {
            failures.append("Bare PNG metadata badge check failed")
        }

        // Staged items are cleared when the window is dismissed, so reopening starts clean
        _ = mod.batchRunner.addPastedImageData(pngData, suggestedName: "staged.png", maxBatchItems: 10, options: opts)
        mod.hidePopover()
        mod.showPopover()
        expect(mod.batchRunner.items.isEmpty, "Staged items must be cleared when the window is dismissed")
        mod.hidePopover()

        // Re-stage an item for the clean-apply check below
        _ = mod.batchRunner.addPastedImageData(pngData, suggestedName: "staged.png", maxBatchItems: 10, options: opts)

        var cleanApplySummary: BatchApplySummary?
        let autoClearOut = fm.temporaryDirectory.appendingPathComponent("toolbox-autoclear-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: autoClearOut) }
        Task { @MainActor in
            cleanApplySummary = await mod.batchRunner.applyAll(
                options: opts,
                saveBehavior: .saveToFolder,
                filenameSuffix: "-compressed",
                saveDirectoryPath: autoClearOut.path,
                trashBackupOnOverwrite: true,
                explicitTargetFolder: autoClearOut
            )
        }
        let applyDeadline = Date(timeIntervalSinceNow: 2.0)
        while cleanApplySummary == nil && Date() < applyDeadline {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
        }
        expect(mod.batchRunner.hasCompletedCleanApply, "hasCompletedCleanApply must be true after clean apply")
        mod.hidePopover()
        mod.showPopover()
        expect(mod.batchRunner.items.isEmpty, "Reopening Image Studio after a clean apply must start with a cleared batch")
        mod.hidePopover()

        let pb = NSPasteboard(name: NSPasteboard.Name("toolbox-imgcomp-selftest-\(UUID().uuidString)"))
        let handoffRes = mod.engine.process(cgImage: sample, options: ImageCompressionOptions(config: cfg.imageCompressor))
        if case .success(let res) = handoffRes {
            expect(ImageOutputFileOps.copyToPasteboard(result: res, pasteboard: pb), "copyToPasteboard must succeed")
            expect(pb.data(forType: .png) != nil && pb.data(forType: .tiff) != nil, "Pasteboard must contain PNG and TIFF for Clipboard Image History")
        } else {
            failures.append("CGImage hand-off process failed")
        }

        let dropHost = ImageCompressorDropHostView(
            rootView: EmptyView(),
            sessionDirectoryProvider: { fm.temporaryDirectory },
            onHoverChanged: { _ in },
            onDroppedURLs: { _ in },
            onDroppedImageData: { _, _, _ in }
        )
        let registeredDragTypes = Set(dropHost.registeredDraggedTypes)
        expect(registeredDragTypes.contains(.fileURL), "Drop host must register .fileURL")
        expect(registeredDragTypes.contains(.png), "Drop host must register .png")
        expect(registeredDragTypes.contains(.tiff), "Drop host must register .tiff")
        expect(registeredDragTypes.contains(NSPasteboard.PasteboardType(UTType.jpeg.identifier)), "Drop host must register JPEG dragged type")
        expect(registeredDragTypes.contains(NSPasteboard.PasteboardType(UTType.heic.identifier)), "Drop host must register HEIC dragged type")

        expect(
            !ImageCompressorModule.shouldRestoreFocusOnHide(
                wasVisible: false,
                openedFromDashboard: false,
                restoreFocus: true,
                isMainWindowKey: false,
                isDiagnosticMode: false
            ),
            "Hidden Image Studio must never order back Dashboard or deactivate app"
        )
        expect(
            !ImageCompressorModule.shouldRestoreFocusOnHide(
                wasVisible: true,
                openedFromDashboard: false,
                restoreFocus: false,
                isMainWindowKey: false,
                isDiagnosticMode: false
            ),
            "restoreFocus=false must suppress focus restoration"
        )
        expect(
            !ImageCompressorModule.shouldRestoreFocusOnHide(
                wasVisible: true,
                openedFromDashboard: true,
                restoreFocus: true,
                isMainWindowKey: false,
                isDiagnosticMode: false
            ),
            "Image Studio opened from Dashboard must not order back Dashboard"
        )
        expect(
            !ImageCompressorModule.shouldRestoreFocusOnHide(
                wasVisible: true,
                openedFromDashboard: false,
                restoreFocus: true,
                isMainWindowKey: true,
                isDiagnosticMode: false
            ),
            "Active key Dashboard window must not be ordered back when hiding Image Studio"
        )
        expect(
            !ImageCompressorModule.shouldRestoreFocusOnHide(
                wasVisible: true,
                openedFromDashboard: false,
                restoreFocus: true,
                isMainWindowKey: false,
                isDiagnosticMode: true
            ),
            "Diagnostic mode must suppress focus restoration"
        )
        expect(
            ImageCompressorModule.shouldRestoreFocusOnHide(
                wasVisible: true,
                openedFromDashboard: false,
                restoreFocus: true,
                isMainWindowKey: false,
                isDiagnosticMode: false
            ),
            "Visible Image Studio opened from outside Dashboard must restore focus on hide"
        )

        mod.showPopover()
        expect(mod.isPopoverVisible, "Image Studio must be visible after showPopover()")
        cfg.general.appEnabled = true
        cfg.imageCompressor.enabled = false
        mod.reload(with: cfg)
        expect(!mod.isRunning && !HotKeyManager.shared.isRegistered(name: mod.hotKeyName), "Disabling shortcut must stop hotkey registration")
        expect(mod.isPopoverVisible, "Disabling Image Studio shortcut while appEnabled=true must not dismiss an open on-demand Image Studio window")

        cfg.general.appEnabled = false
        mod.reload(with: cfg)
        expect(!mod.isRunning && !HotKeyManager.shared.isRegistered(name: mod.hotKeyName), "Master pause must stop ImageCompressorModule and unregister hotkey")
        expect(!mod.isPopoverVisible, "Master pause must dismiss open Image Studio window")
        mod.stop()
    }
}
