import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Shared image encoding, alpha flattening, and output filename helpers used by
/// Quick Screenshot and Image Compressor without coupling the two feature modules.
enum ImageEncoding {
    nonisolated static func cgColor(for background: ImageOpaqueBackground) -> CGColor {
        switch background {
        case .white:
            return CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
        case .black:
            return CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)
        }
    }

    nonisolated static func hasAlphaChannel(_ image: CGImage) -> Bool {
        switch image.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast:
            return false
        default:
            return true
        }
    }

    /// Composites `image` onto an opaque `background` surface (`noneSkipLast`) in `targetColorSpace`
    /// (defaults to sRGB) so transparent regions flatten predictably before JPEG encoding.
    nonisolated static func flattenAlpha(
        _ image: CGImage,
        background: ImageOpaqueBackground = .white,
        targetColorSpace: CGColorSpace? = nil
    ) -> CGImage? {
        let width = image.width
        let height = image.height
        guard width > 0, height > 0 else { return nil }
        let colorSpace = targetColorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)
        guard let colorSpace,
              let opaqueCtx = CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
              ) else {
            return nil
        }

        opaqueCtx.setFillColor(cgColor(for: background))
        opaqueCtx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        opaqueCtx.interpolationQuality = .high
        opaqueCtx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return opaqueCtx.makeImage()
    }

    nonisolated static func encodePNG(
        _ image: CGImage,
        properties: [CFString: Any]? = nil
    ) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(
            data,
            UTType.png.identifier as CFString,
            1,
            nil
        ) else {
            return nil
        }
        CGImageDestinationAddImage(dest, image, properties as CFDictionary?)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return data as Data
    }

    nonisolated static func encodeJPEG(
        _ image: CGImage,
        quality: Double = 0.9,
        background: ImageOpaqueBackground = .white,
        targetColorSpace: CGColorSpace? = nil,
        properties: [CFString: Any]? = nil
    ) -> Data? {
        let surface: CGImage
        if hasAlphaChannel(image) || targetColorSpace == nil {
            guard let flattened = flattenAlpha(image, background: background, targetColorSpace: targetColorSpace) else {
                return nil
            }
            surface = flattened
        } else {
            surface = image
        }

        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(
            data,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ) else {
            return nil
        }
        let clampedQuality = min(max(quality, 0.1), 1.0)
        var merged = properties ?? [:]
        merged[kCGImageDestinationLossyCompressionQuality] = clampedQuality
        CGImageDestinationAddImage(dest, surface, merged as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return data as Data
    }

    nonisolated static func uniqueFileURL(
        in dirURL: URL,
        preferredFilename: String,
        collisionSeparator: String = "-"
    ) -> URL {
        let fm = FileManager.default
        let initial = dirURL.appendingPathComponent(preferredFilename)
        if !fm.fileExists(atPath: initial.path) {
            return initial
        }
        let stem = (preferredFilename as NSString).deletingPathExtension
        let ext = (preferredFilename as NSString).pathExtension
        for idx in 2...9999 {
            let candidateName = ext.isEmpty
                ? "\(stem)\(collisionSeparator)\(idx)"
                : "\(stem)\(collisionSeparator)\(idx).\(ext)"
            let candidate = dirURL.appendingPathComponent(candidateName)
            if !fm.fileExists(atPath: candidate.path) {
                return candidate
            }
        }
        return ext.isEmpty
            ? dirURL.appendingPathComponent(UUID().uuidString)
            : dirURL.appendingPathComponent("\(UUID().uuidString).\(ext)")
    }

    nonisolated static func sanitizeFilenameStem(
        _ raw: String,
        fallback: String = "image"
    ) -> String {
        let forbidden = CharacterSet(charactersIn: "/:\\\0\r\n").union(.controlCharacters)
        var cleaned = raw.components(separatedBy: forbidden).joined(separator: "_")
        while cleaned.hasPrefix(".") || cleaned.hasPrefix(" ") {
            cleaned.removeFirst()
        }
        cleaned = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? fallback : cleaned
    }
}
