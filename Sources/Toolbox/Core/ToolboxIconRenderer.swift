import AppKit
import CoreGraphics
import SwiftUI

/// Color palette describing a rendered Toolbox Fused Gear app icon.
struct AppIconPalette: Equatable {
    let tileTop: NSColor
    let tileBottom: NSColor
    let radialGlow: NSColor
    let topSpecularAlpha: CGFloat
    let borderStroke: NSColor
    let gearTop: NSColor
    let gearBottom: NSColor
    let gearRimStroke: NSColor
    let gearShadowColor: NSColor
    let apertureTop: NSColor
    let apertureBottom: NSColor
    let apertureShadowColor: NSColor
    let isOpenCenter: Bool
    let inlayTop: NSColor
    let inlayBottom: NSColor
    let inlayRim: NSColor

    init(
        tileTop: NSColor,
        tileBottom: NSColor,
        radialGlow: NSColor,
        topSpecularAlpha: CGFloat,
        borderStroke: NSColor,
        gearTop: NSColor,
        gearBottom: NSColor,
        gearRimStroke: NSColor,
        gearShadowColor: NSColor,
        apertureTop: NSColor,
        apertureBottom: NSColor,
        apertureShadowColor: NSColor,
        isOpenCenter: Bool = false,
        inlayTop: NSColor,
        inlayBottom: NSColor,
        inlayRim: NSColor
    ) {
        self.tileTop = tileTop
        self.tileBottom = tileBottom
        self.radialGlow = radialGlow
        self.topSpecularAlpha = topSpecularAlpha
        self.borderStroke = borderStroke
        self.gearTop = gearTop
        self.gearBottom = gearBottom
        self.gearRimStroke = gearRimStroke
        self.gearShadowColor = gearShadowColor
        self.apertureTop = apertureTop
        self.apertureBottom = apertureBottom
        self.apertureShadowColor = apertureShadowColor
        self.isOpenCenter = isOpenCenter
        self.inlayTop = inlayTop
        self.inlayBottom = inlayBottom
        self.inlayRim = inlayRim
    }
}

/// Programmatic CoreGraphics renderer for the Toolbox Fused Gear brand icon across all sizes,
/// curated colorways, Red/Muted/Gold inlay finishes, auto Light/Dark resolution, and
/// monochrome macOS menu bar template states.
enum ToolboxIconRenderer {
    private static let srgb = CGColorSpace(name: CGColorSpace.sRGB)!
    private static let tileRect = CGRect(x: 100, y: 100, width: 824, height: 824)
    private static let tileRadius: CGFloat = 186
    private static let gearCenter = CGPoint(x: 512, y: 512)
    private static let innerApertureR: CGFloat = 204

    private struct CacheKey: Hashable {
        let preset: AppIconPreset
        let inlayStyle: AppIconInlayStyle
        let pixelSize: Int
    }

    @MainActor
    private static var iconCache: [CacheKey: NSImage] = [:]

    /// Returns whether macOS is currently in Dark Mode.
    @MainActor
    static func isSystemDarkAppearance() -> Bool {
        NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }

    /// Normal users always receive default TOYO Red; Supporters unlock all curated presets
    /// (and optional automatic Light/Dark switching between Paper and Graphite).
    static func effectivePreset(
        requested: AppIconPreset,
        isSupporter: Bool,
        followsAppearance: Bool = false,
        isDarkAppearance: Bool? = nil
    ) -> AppIconPreset {
        guard isSupporter else { return .toyoRed }
        if followsAppearance {
            let isDark: Bool
            if let isDarkAppearance {
                isDark = isDarkAppearance
            } else {
                isDark = MainActor.assumeIsolated { isSystemDarkAppearance() }
            }
            return isDark ? .graphiteDark : .paperLight
        }
        return requested
    }

    /// Normal users always receive Red inlay; Supporters unlock Red, Muted, and Gold inlays.
    static func effectiveInlayStyle(requested: AppIconInlayStyle, isSupporter: Bool) -> AppIconInlayStyle {
        isSupporter ? requested : .red
    }

    /// Subtle SwiftUI accent tint for the Dashboard header banner matching the active icon colorway.
    static func headerAccentColor(
        for requestedPreset: AppIconPreset,
        isSupporter: Bool,
        followsAppearance: Bool = false,
        isDarkAppearance: Bool? = nil
    ) -> Color {
        let preset = effectivePreset(
            requested: requestedPreset,
            isSupporter: isSupporter,
            followsAppearance: followsAppearance,
            isDarkAppearance: isDarkAppearance
        )
        switch preset {
        case .toyoRed: return Color(red: 0.92, green: 0.30, blue: 0.24)
        case .paperLight, .graphiteDark, .muted: return ToolboxTheme.accentBlue
        case .slate: return Color(red: 0.42, green: 0.52, blue: 0.63)
        case .cobalt: return Color(red: 0.20, green: 0.45, blue: 0.94)
        case .teal: return Color(red: 0.12, green: 0.58, blue: 0.66)
        case .pine: return Color(red: 0.14, green: 0.55, blue: 0.44)
        case .olive: return Color(red: 0.48, green: 0.54, blue: 0.32)
        case .amber: return Color(red: 0.96, green: 0.64, blue: 0.14)
        case .copper: return Color(red: 0.83, green: 0.45, blue: 0.29)
        case .violet: return Color(red: 0.48, green: 0.35, blue: 0.96)
        }
    }

    /// Resolves the exact color palette for a curated preset, Supporter state, and inlay finish.
    static func palette(
        for requestedPreset: AppIconPreset,
        isSupporter: Bool,
        inlayStyle requestedInlay: AppIconInlayStyle = .gold,
        followsAppearance: Bool = false,
        isDarkAppearance: Bool? = nil,
        applySupporterGating: Bool = true
    ) -> AppIconPalette {
        let preset = applySupporterGating
            ? effectivePreset(
                requested: requestedPreset,
                isSupporter: isSupporter,
                followsAppearance: followsAppearance,
                isDarkAppearance: isDarkAppearance
            )
            : requestedPreset
        let inlay = effectiveInlayStyle(requested: requestedInlay, isSupporter: isSupporter)

        let inlayTop: NSColor
        let inlayBottom: NSColor
        let inlayRim: NSColor
        switch inlay {
        case .gold:
            inlayTop = preset == .muted ? hex(0xE8CF8E) : hex(0xFFE066)
            inlayBottom = preset == .muted ? hex(0xB8934A) : hex(0xD48806)
            inlayRim = preset == .muted ? hex(0xF5E7C4, 0.45) : hex(0xFFF6C2, 0.55)
        case .muted:
            inlayTop = preset == .graphiteDark ? hex(0x6D737F) : hex(0x8A8E96)
            inlayBottom = preset == .graphiteDark ? hex(0x4E535C) : hex(0x63676E)
            inlayRim = NSColor.white.withAlphaComponent(0.18)
        case .red:
            inlayTop = hex(0xFF6352)
            inlayBottom = hex(0xD4231B)
            inlayRim = hex(0xFFAA9E, 0.35)
        }

        let obsidianTop = hex(0x2E3440)
        let obsidianBottom = hex(0x13171F)
        let creamTop = hex(0xFFFBF2)
        let creamBottom = hex(0xEAE0CB)

        switch preset {
        case .toyoRed:
            return AppIconPalette(
                tileTop: hex(0xF34D3E),
                tileBottom: hex(0xB81D19),
                radialGlow: hex(0xFF8C73, 0.32),
                topSpecularAlpha: 0.18,
                borderStroke: NSColor.white.withAlphaComponent(0.22),
                gearTop: obsidianTop,
                gearBottom: obsidianBottom,
                gearRimStroke: NSColor.white.withAlphaComponent(0.16),
                gearShadowColor: hex(0x520906, 0.48),
                apertureTop: creamTop,
                apertureBottom: creamBottom,
                apertureShadowColor: hex(0x141820, 0.24),
                inlayTop: inlayTop,
                inlayBottom: inlayBottom,
                inlayRim: inlayRim
            )

        case .cobalt:
            return AppIconPalette(
                tileTop: hex(0x2F72F0),
                tileBottom: hex(0x123C9E),
                radialGlow: hex(0x78AAFF, 0.30),
                topSpecularAlpha: 0.18,
                borderStroke: NSColor.white.withAlphaComponent(0.22),
                gearTop: obsidianTop,
                gearBottom: obsidianBottom,
                gearRimStroke: NSColor.white.withAlphaComponent(0.16),
                gearShadowColor: hex(0x061542, 0.48),
                apertureTop: creamTop,
                apertureBottom: creamBottom,
                apertureShadowColor: hex(0x141820, 0.24),
                inlayTop: inlayTop,
                inlayBottom: inlayBottom,
                inlayRim: inlayRim
            )

        case .teal:
            return AppIconPalette(
                tileTop: hex(0x1A90A3),
                tileBottom: hex(0x084657),
                radialGlow: hex(0x5CE0F2, 0.26),
                topSpecularAlpha: 0.16,
                borderStroke: NSColor.white.withAlphaComponent(0.20),
                gearTop: obsidianTop,
                gearBottom: obsidianBottom,
                gearRimStroke: NSColor.white.withAlphaComponent(0.16),
                gearShadowColor: hex(0x031E26, 0.48),
                apertureTop: creamTop,
                apertureBottom: creamBottom,
                apertureShadowColor: hex(0x141820, 0.24),
                inlayTop: inlayTop,
                inlayBottom: inlayBottom,
                inlayRim: inlayRim
            )

        case .pine:
            return AppIconPalette(
                tileTop: hex(0x1F856B),
                tileBottom: hex(0x0B3E33),
                radialGlow: hex(0x5BE0BE, 0.24),
                topSpecularAlpha: 0.15,
                borderStroke: NSColor.white.withAlphaComponent(0.18),
                gearTop: obsidianTop,
                gearBottom: obsidianBottom,
                gearRimStroke: NSColor.white.withAlphaComponent(0.16),
                gearShadowColor: hex(0x041C16, 0.50),
                apertureTop: creamTop,
                apertureBottom: creamBottom,
                apertureShadowColor: hex(0x141820, 0.24),
                inlayTop: inlayTop,
                inlayBottom: inlayBottom,
                inlayRim: inlayRim
            )

        case .amber:
            return AppIconPalette(
                tileTop: hex(0xFFBC38),
                tileBottom: hex(0xDB6D06),
                radialGlow: hex(0xFFE484, 0.34),
                topSpecularAlpha: 0.20,
                borderStroke: NSColor.white.withAlphaComponent(0.24),
                gearTop: obsidianTop,
                gearBottom: obsidianBottom,
                gearRimStroke: NSColor.white.withAlphaComponent(0.16),
                gearShadowColor: hex(0x632A00, 0.44),
                apertureTop: creamTop,
                apertureBottom: creamBottom,
                apertureShadowColor: hex(0x141820, 0.24),
                inlayTop: inlayTop,
                inlayBottom: inlayBottom,
                inlayRim: inlayRim
            )

        case .violet:
            return AppIconPalette(
                tileTop: hex(0x7A5AF8),
                tileBottom: hex(0x3B21AD),
                radialGlow: hex(0xB39DFF, 0.30),
                topSpecularAlpha: 0.18,
                borderStroke: NSColor.white.withAlphaComponent(0.22),
                gearTop: obsidianTop,
                gearBottom: obsidianBottom,
                gearRimStroke: NSColor.white.withAlphaComponent(0.16),
                gearShadowColor: hex(0x190B54, 0.50),
                apertureTop: creamTop,
                apertureBottom: creamBottom,
                apertureShadowColor: hex(0x141820, 0.24),
                inlayTop: inlayTop,
                inlayBottom: inlayBottom,
                inlayRim: inlayRim
            )

        case .paperLight:
            return AppIconPalette(
                tileTop: hex(0xF6F2E9),
                tileBottom: hex(0xD4CCBC),
                radialGlow: NSColor.white.withAlphaComponent(0.50),
                topSpecularAlpha: 0.22,
                borderStroke: hex(0x1E2430, 0.18),
                gearTop: obsidianTop,
                gearBottom: obsidianBottom,
                gearRimStroke: NSColor.white.withAlphaComponent(0.16),
                gearShadowColor: hex(0x1D222B, 0.28),
                apertureTop: hex(0xFFFDF8),
                apertureBottom: hex(0xEFE6D4),
                apertureShadowColor: hex(0x141820, 0.22),
                inlayTop: inlayTop,
                inlayBottom: inlayBottom,
                inlayRim: inlayRim
            )

        case .graphiteDark:
            return AppIconPalette(
                tileTop: hex(0x313948),
                tileBottom: hex(0x141821),
                radialGlow: hex(0x5E6F8A, 0.26),
                topSpecularAlpha: 0.13,
                borderStroke: NSColor.white.withAlphaComponent(0.20),
                gearTop: hex(0xFFFBF2),
                gearBottom: hex(0xE2D6BF),
                gearRimStroke: NSColor.white.withAlphaComponent(0.65),
                gearShadowColor: NSColor.black.withAlphaComponent(0.55),
                apertureTop: hex(0x282E3A),
                apertureBottom: hex(0x151922),
                apertureShadowColor: NSColor.black.withAlphaComponent(0.36),
                inlayTop: inlayTop,
                inlayBottom: inlayBottom,
                inlayRim: inlayRim
            )

        case .muted:
            return AppIconPalette(
                tileTop: hex(0xBDB9B1),
                tileBottom: hex(0x948F86),
                radialGlow: NSColor.white.withAlphaComponent(0.24),
                topSpecularAlpha: 0.12,
                borderStroke: hex(0x1E2229, 0.14),
                gearTop: hex(0x4D5057),
                gearBottom: hex(0x32353B),
                gearRimStroke: NSColor.white.withAlphaComponent(0.14),
                gearShadowColor: hex(0x1B1D22, 0.26),
                apertureTop: hex(0xF0EDE7),
                apertureBottom: hex(0xDCD7CE),
                apertureShadowColor: hex(0x1B1D22, 0.18),
                isOpenCenter: true,
                inlayTop: inlayTop,
                inlayBottom: inlayBottom,
                inlayRim: inlayRim
            )

        case .slate:
            return AppIconPalette(
                tileTop: hex(0x6C8299),
                tileBottom: hex(0x415266),
                radialGlow: hex(0xB4C9DE, 0.22),
                topSpecularAlpha: 0.14,
                borderStroke: NSColor.white.withAlphaComponent(0.18),
                gearTop: hex(0x2F3640),
                gearBottom: hex(0x191E26),
                gearRimStroke: NSColor.white.withAlphaComponent(0.16),
                gearShadowColor: hex(0x111A24, 0.40),
                apertureTop: hex(0xF4F6F8),
                apertureBottom: hex(0xDDE3E9),
                apertureShadowColor: hex(0x141820, 0.20),
                isOpenCenter: true,
                inlayTop: inlayTop,
                inlayBottom: inlayBottom,
                inlayRim: inlayRim
            )

        case .olive:
            return AppIconPalette(
                tileTop: hex(0x707B4E),
                tileBottom: hex(0x41492B),
                radialGlow: hex(0xB5C28A, 0.22),
                topSpecularAlpha: 0.15,
                borderStroke: NSColor.white.withAlphaComponent(0.18),
                gearTop: obsidianTop,
                gearBottom: obsidianBottom,
                gearRimStroke: NSColor.white.withAlphaComponent(0.16),
                gearShadowColor: hex(0x1B1F11, 0.48),
                apertureTop: creamTop,
                apertureBottom: creamBottom,
                apertureShadowColor: hex(0x141820, 0.24),
                inlayTop: inlayTop,
                inlayBottom: inlayBottom,
                inlayRim: inlayRim
            )

        case .copper:
            return AppIconPalette(
                tileTop: hex(0xD4744A),
                tileBottom: hex(0x8C3D22),
                radialGlow: hex(0xFFB591, 0.26),
                topSpecularAlpha: 0.17,
                borderStroke: NSColor.white.withAlphaComponent(0.20),
                gearTop: obsidianTop,
                gearBottom: obsidianBottom,
                gearRimStroke: NSColor.white.withAlphaComponent(0.16),
                gearShadowColor: hex(0x3D170A, 0.48),
                apertureTop: creamTop,
                apertureBottom: creamBottom,
                apertureShadowColor: hex(0x141820, 0.24),
                inlayTop: inlayTop,
                inlayBottom: inlayBottom,
                inlayRim: inlayRim
            )
        }
    }

    // MARK: - App Icon Rendering

    /// Returns a cached Retina `NSImage` of the Toolbox Fused Gear icon at `pixelSize × pixelSize`.
    @MainActor
    static func cachedAppIcon(
        preset: AppIconPreset,
        isSupporter: Bool,
        inlayStyle: AppIconInlayStyle = .gold,
        followsAppearance: Bool = false,
        isDarkAppearance: Bool? = nil,
        applySupporterGating: Bool = true,
        pixelSize: Int = 512
    ) -> NSImage {
        let effective = applySupporterGating
            ? effectivePreset(
                requested: preset,
                isSupporter: isSupporter,
                followsAppearance: followsAppearance,
                isDarkAppearance: isDarkAppearance
            )
            : preset
        let effectiveInlay = effectiveInlayStyle(requested: inlayStyle, isSupporter: isSupporter)
        let key = CacheKey(
            preset: effective,
            inlayStyle: effectiveInlay,
            pixelSize: pixelSize
        )
        if let hit = iconCache[key] {
            return hit
        }
        let img = renderAppIcon(
            preset: effective,
            isSupporter: isSupporter,
            inlayStyle: effectiveInlay,
            followsAppearance: false,
            applySupporterGating: false,
            pixelSize: pixelSize
        )
        if iconCache.count > 96 {
            iconCache.removeAll()
        }
        iconCache[key] = img
        return img
    }

    /// Renders the exact 6. Red Inlay (or Supporter Muted/Gold Inlay) Fused Gear icon at `pixelSize × pixelSize`.
    static func renderAppIcon(
        preset: AppIconPreset = .toyoRed,
        isSupporter: Bool = false,
        inlayStyle: AppIconInlayStyle = .gold,
        followsAppearance: Bool = false,
        isDarkAppearance: Bool? = nil,
        applySupporterGating: Bool = true,
        pixelSize: Int = 512
    ) -> NSImage {
        let pal = palette(
            for: preset,
            isSupporter: isSupporter,
            inlayStyle: inlayStyle,
            followsAppearance: followsAppearance,
            isDarkAppearance: isDarkAppearance,
            applySupporterGating: applySupporterGating
        )

        guard let ctx = CGContext(
            data: nil,
            width: pixelSize,
            height: pixelSize,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: srgb,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return NSImage(size: NSSize(width: pixelSize, height: pixelSize))
        }

        let scale = CGFloat(pixelSize) / 1024.0
        ctx.translateBy(x: 0, y: CGFloat(pixelSize))
        ctx.scaleBy(x: scale, y: -scale)
        ctx.interpolationQuality = .high
        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)

        let tPath = CGPath(roundedRect: tileRect, cornerWidth: tileRadius, cornerHeight: tileRadius, transform: nil)

        // 1. Enamel squircle tile
        fillLinearGradient(ctx, path: tPath, colors: [pal.tileTop, pal.tileBottom], start: CGPoint(x: 512, y: 100), end: CGPoint(x: 512, y: 924))
        fillRadialGradient(
            ctx,
            path: tPath,
            colors: [pal.radialGlow, pal.radialGlow.withAlphaComponent(0)],
            locations: [0, 1],
            startCenter: CGPoint(x: 512, y: 210),
            startRadius: 20,
            endCenter: CGPoint(x: 512, y: 360),
            endRadius: 540
        )
        fillLinearGradient(
            ctx,
            path: tPath,
            colors: [NSColor.white.withAlphaComponent(pal.topSpecularAlpha), NSColor.white.withAlphaComponent(0)],
            start: CGPoint(x: 512, y: 100),
            end: CGPoint(x: 512, y: 460)
        )
        strokePath(ctx, path: rr(tileRect.insetBy(dx: 3, dy: 3), tileRadius - 3), color: pal.borderStroke, lineWidth: 5)

        ctx.saveGState()
        ctx.addPath(tPath)
        ctx.clip()

        let gPath = gearPath()
        let creamCircle = circlePath(gearCenter, innerApertureR + 5)

        // 2. Outer gear cast shadow onto the enamel tile
        if pal.isOpenCenter {
            withShadow(ctx, dx: 0, dy: 20, blur: 32, scale: scale, color: pal.gearShadowColor) {
                ctx.saveGState()
                ctx.beginTransparencyLayer(auxiliaryInfo: nil)
                fillSolid(ctx, path: gPath, color: pal.gearBottom)
                ctx.saveGState()
                ctx.setBlendMode(.destinationOut)
                fillSolid(ctx, path: circlePath(gearCenter, innerApertureR), color: .black)
                ctx.restoreGState()
                ctx.endTransparencyLayer()
                ctx.restoreGState()
            }
        } else {
            withShadow(ctx, dx: 0, dy: 20, blur: 32, scale: scale, color: pal.gearShadowColor) {
                fillSolid(ctx, path: gPath, color: pal.gearBottom)
            }

            // 3. Recessed circular aperture well
            fillLinearGradient(
                ctx,
                path: creamCircle,
                colors: [pal.apertureTop, pal.apertureBottom],
                start: CGPoint(x: 512, y: 512 - innerApertureR),
                end: CGPoint(x: 512, y: 512 + innerApertureR)
            )
        }

        // 4. Unified Gear Ring + Fused Spanner in a single transparency layer (zero seam + shared shadow)
        withShadow(ctx, dx: 0, dy: 9, blur: 15, scale: scale, color: pal.apertureShadowColor) {
            ctx.saveGState()
            ctx.beginTransparencyLayer(auxiliaryInfo: nil)

            // Gear ring body
            fillLinearGradient(ctx, path: gPath, colors: [pal.gearTop, pal.gearBottom], start: CGPoint(x: 512, y: 150), end: CGPoint(x: 512, y: 880))
            ctx.saveGState()
            ctx.addPath(gPath)
            ctx.clip()
            strokePath(ctx, path: gPath, color: pal.gearRimStroke, lineWidth: 7)
            ctx.restoreGState()

            // Punch out inner aperture
            ctx.saveGState()
            ctx.setBlendMode(.destinationOut)
            fillSolid(ctx, path: circlePath(gearCenter, innerApertureR), color: .black)
            ctx.restoreGState()

            // Seamless fused sleek spanner with anodized inlay (Red by default, Gold for Supporters)
            ctx.saveGState()
            ctx.addPath(circlePath(gearCenter, innerApertureR + 26))
            ctx.clip()

            let spannerLocal = sleekSpannerPath()
            let spannerCanvas = transformPath(spannerLocal, center: gearCenter, angle: 0.785398)
            fillLinearGradient(ctx, path: spannerCanvas, colors: [pal.gearTop, pal.gearBottom], start: CGPoint(x: 512, y: 150), end: CGPoint(x: 512, y: 880))

            // Specular rim strictly inside aperture (no whiskers inside gear ring)
            ctx.saveGState()
            ctx.addPath(circlePath(gearCenter, innerApertureR - 1))
            ctx.clip()
            ctx.addPath(spannerCanvas)
            ctx.clip()
            strokePath(ctx, path: spannerCanvas, color: pal.gearRimStroke, lineWidth: 5)
            ctx.restoreGState()

            // Recessed anodized shaft inlay (TOYO Red for standard users, Metallic Gold for Supporters)
            ctx.saveGState()
            ctx.addPath(spannerCanvas)
            ctx.clip()
            let inlayPath = transformPath(rr(-14, 68, 28, 108, 14), center: gearCenter, angle: 0.785398)
            fillLinearGradient(
                ctx,
                path: inlayPath,
                colors: [pal.inlayTop, pal.inlayBottom],
                start: CGPoint(x: 475, y: 550),
                end: CGPoint(x: 385, y: 640)
            )
            strokePath(ctx, path: inlayPath, color: pal.inlayRim, lineWidth: 2)
            ctx.restoreGState()

            ctx.restoreGState()
            ctx.endTransparencyLayer()
            ctx.restoreGState()
        }

        ctx.restoreGState()

        guard let cgImage = ctx.makeImage() else {
            return NSImage(size: NSSize(width: pixelSize, height: pixelSize))
        }
        let image = NSImage(size: NSSize(width: pixelSize, height: pixelSize))
        let rep = NSBitmapImageRep(cgImage: cgImage)
        rep.size = NSSize(width: pixelSize, height: pixelSize)
        image.addRepresentation(rep)
        return image
    }

    // MARK: - Monochrome Status Bar Template Icon

    /// Renders the crisp monochrome macOS status bar template icon.
    /// - `.gearSpanner`: Fused Gear + spanner silhouette (filled when active, outlined when paused).
    /// - `.spannerOnly`: Standalone 45° sculpted C-spanner silhouette (filled when active, outlined when paused).
    static func renderStatusBarIcon(
        isActive: Bool = true,
        style: MenuBarIconStyle = .gearSpanner
    ) -> NSImage {
        let size = NSSize(width: 20, height: 20)
        let image = NSImage(size: size, flipped: true) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            let isDark = NSAppearance.currentDrawing().bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let ink: NSColor = isDark ? .white : .black

            switch style {
            case .gearSpanner:
                // Map our 1024-unit gear geometry (extent ~164..860 = 696 units) into 18pt centered in a 20×20pt canvas.
                let targetSpan: CGFloat = 18.0
                let gearSpan: CGFloat = 696.0
                let scale = targetSpan / gearSpan

                ctx.saveGState()
                ctx.translateBy(x: rect.midX, y: rect.midY)
                ctx.scaleBy(x: scale, y: scale)
                ctx.translateBy(x: -512, y: -512)
                ctx.setAllowsAntialiasing(true)
                ctx.setShouldAntialias(true)

                let gPath = gearPath(rootRadius: 274, tipRadius: 350, cornerRadius: 26)
                let spannerCanvas = transformPath(
                    sleekSpannerPath(
                        headRadius: 112,
                        headY: -22,
                        mouthHalfWidth: 42,
                        mouthDepthFromCenter: 34,
                        neckShaftHalfWidth: 40,
                        baseShaftHalfWidth: 46
                    ),
                    center: gearCenter,
                    angle: 0.785398
                )

                if isActive {
                    // Crisp filled monochrome negative-space fused gear + spanner
                    ctx.beginTransparencyLayer(auxiliaryInfo: nil)
                    fillSolid(ctx, path: gPath, color: ink)

                    ctx.saveGState()
                    ctx.setBlendMode(.destinationOut)
                    fillSolid(ctx, path: circlePath(gearCenter, 214), color: .black)
                    ctx.restoreGState()

                    ctx.saveGState()
                    ctx.addPath(circlePath(gearCenter, 236))
                    ctx.clip()
                    fillSolid(ctx, path: spannerCanvas, color: ink)
                    ctx.restoreGState()

                    ctx.endTransparencyLayer()
                } else {
                    // Distinct paused state: crisp outlined gear silhouette + hollow spanner
                    let strokeW = 1.25 / scale
                    strokePath(ctx, path: gPath, color: ink, lineWidth: strokeW)

                    ctx.saveGState()
                    ctx.addPath(circlePath(gearCenter, 216))
                    ctx.clip()
                    strokePath(ctx, path: spannerCanvas, color: ink, lineWidth: strokeW * 0.92)
                    ctx.restoreGState()
                }

                ctx.restoreGState()

            case .spannerOnly:
                // Standalone 45° sculpted C-spanner with rounded box-end tail filling ~17pt in a 20×20pt canvas.
                let spannerSpan: CGFloat = 392.0
                let scale: CGFloat = 17.2 / spannerSpan

                ctx.saveGState()
                ctx.translateBy(x: rect.midX, y: rect.midY)
                ctx.scaleBy(x: scale, y: scale)
                ctx.rotate(by: 0.785398)
                ctx.setAllowsAntialiasing(true)
                ctx.setShouldAntialias(true)

                let spannerPath = standaloneSpannerPath()
                if isActive {
                    ctx.addPath(spannerPath)
                    ctx.setFillColor(ink.cgColor)
                    ctx.fillPath(using: .evenOdd)
                } else {
                    let strokeW = 1.3 / scale
                    strokePath(ctx, path: spannerPath, color: ink, lineWidth: strokeW)
                }

                ctx.restoreGState()
            }
            return true
        }
        image.isTemplate = true
        return image
    }

    private static func standaloneSpannerPath() -> CGPath {
        let path = CGMutablePath()
        let headRadius: CGFloat = 98
        let headY: CGFloat = -114
        let mouthHalfWidth: CGFloat = 38
        let mouthDepthFromCenter: CGFloat = 30
        let shaftHalfWidth: CGFloat = 32
        let tailY: CGFloat = 146
        let tailRadius: CGFloat = 54
        let holeRadius: CGFloat = 22

        let headCenter = CGPoint(x: 0, y: headY)
        let tailCenter = CGPoint(x: 0, y: tailY)
        let topDeltaY = sqrt(max(1, headRadius * headRadius - mouthHalfWidth * mouthHalfWidth))
        let tipRightAngle = atan2(-topDeltaY, mouthHalfWidth)
        let tipLeftAngle = atan2(-topDeltaY, -mouthHalfWidth)
        let neckAngleRight: CGFloat = 1.15
        let neckAngleLeft: CGFloat = CGFloat.pi - 1.15

        let rTipOuter = polar(headCenter, headRadius, tipRightAngle + 0.17)
        let rTipCtrl = CGPoint(x: mouthHalfWidth + 10, y: headY - topDeltaY + 10)
        let rMouthEntry = CGPoint(x: mouthHalfWidth, y: headY - topDeltaY + 28)
        let lMouthEntry = CGPoint(x: -mouthHalfWidth, y: headY - topDeltaY + 28)
        let lTipCtrl = CGPoint(x: -mouthHalfWidth - 10, y: headY - topDeltaY + 10)

        let rHeadJoin = polar(headCenter, headRadius, neckAngleRight)
        let lHeadJoin = polar(headCenter, headRadius, neckAngleLeft)
        let neckEndY = headY + headRadius + 34

        let tailJoinAngle = asin(min(0.95, (shaftHalfWidth + 6) / tailRadius))
        let rTailAngle = -CGFloat.pi / 2 + tailJoinAngle
        let lTailAngle = -CGFloat.pi / 2 - tailJoinAngle
        let rTailJoin = polar(tailCenter, tailRadius, rTailAngle)
        let lTailJoin = polar(tailCenter, tailRadius, lTailAngle)

        path.move(to: rTipOuter)
        path.addArc(center: headCenter, radius: headRadius, startAngle: tipRightAngle + 0.17, endAngle: neckAngleRight, clockwise: false)
        path.addQuadCurve(to: CGPoint(x: shaftHalfWidth, y: neckEndY), control: CGPoint(x: shaftHalfWidth, y: rHeadJoin.y + 18))
        path.addLine(to: CGPoint(x: shaftHalfWidth, y: tailY - tailRadius - 18))
        path.addQuadCurve(to: rTailJoin, control: CGPoint(x: shaftHalfWidth, y: rTailJoin.y - 10))
        path.addArc(center: tailCenter, radius: tailRadius, startAngle: rTailAngle, endAngle: lTailAngle + 2 * CGFloat.pi, clockwise: false)
        path.addQuadCurve(to: CGPoint(x: -shaftHalfWidth, y: tailY - tailRadius - 18), control: CGPoint(x: -shaftHalfWidth, y: lTailJoin.y - 10))
        path.addLine(to: CGPoint(x: -shaftHalfWidth, y: neckEndY))
        path.addQuadCurve(to: lHeadJoin, control: CGPoint(x: -shaftHalfWidth, y: lHeadJoin.y + 18))
        path.addArc(center: headCenter, radius: headRadius, startAngle: neckAngleLeft, endAngle: tipLeftAngle - 0.17, clockwise: false)
        path.addQuadCurve(to: lMouthEntry, control: lTipCtrl)

        let mouthBottomY = headY + mouthDepthFromCenter
        let lBotCorner = CGPoint(x: -mouthHalfWidth, y: mouthBottomY - 10)
        let hexApex = CGPoint(x: 0, y: mouthBottomY + 14)
        let rBotCorner = CGPoint(x: mouthHalfWidth, y: mouthBottomY - 10)
        path.addLine(to: CGPoint(x: -mouthHalfWidth, y: mouthBottomY - 22))
        path.addArc(tangent1End: lBotCorner, tangent2End: hexApex, radius: 12)
        path.addArc(tangent1End: hexApex, tangent2End: rBotCorner, radius: 12)
        path.addArc(tangent1End: rBotCorner, tangent2End: rMouthEntry, radius: 12)
        path.addLine(to: rMouthEntry)
        path.addQuadCurve(to: rTipOuter, control: rTipCtrl)
        path.closeSubpath()

        path.addPath(circlePath(tailCenter, holeRadius))
        return path
    }

    // MARK: - Vector Geometry Helpers

    private static func hex(_ value: UInt32, _ alpha: CGFloat = 1.0) -> NSColor {
        let r = CGFloat((value >> 16) & 0xFF) / 255.0
        let g = CGFloat((value >> 8) & 0xFF) / 255.0
        let b = CGFloat(value & 0xFF) / 255.0
        return NSColor(srgbRed: r, green: g, blue: b, alpha: alpha)
    }

    private static func rr(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> CGPath {
        let cr = min(r, min(w, h) / 2)
        return CGPath(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerWidth: cr, cornerHeight: cr, transform: nil)
    }

    private static func rr(_ rect: CGRect, _ r: CGFloat) -> CGPath {
        rr(rect.minX, rect.minY, rect.width, rect.height, r)
    }

    private static func circlePath(_ center: CGPoint, _ radius: CGFloat) -> CGPath {
        CGPath(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2), transform: nil)
    }

    private static func polar(_ center: CGPoint, _ radius: CGFloat, _ angle: CGFloat) -> CGPoint {
        CGPoint(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle))
    }

    private static func roundedPolygon(_ points: [CGPoint], radius: CGFloat) -> CGPath {
        let path = CGMutablePath()
        let count = points.count
        let start = CGPoint(
            x: (points[count - 1].x + points[0].x) / 2,
            y: (points[count - 1].y + points[0].y) / 2
        )
        path.move(to: start)
        for i in 0..<count {
            path.addArc(tangent1End: points[i], tangent2End: points[(i + 1) % count], radius: radius)
        }
        path.closeSubpath()
        return path
    }

    private static func gearPath(
        rootRadius: CGFloat = 274,
        tipRadius: CGFloat = 348,
        cornerRadius: CGFloat = 22
    ) -> CGPath {
        let teeth = 8
        let pitch = 2 * CGFloat.pi / CGFloat(teeth)
        let tipHalf = pitch * 0.185
        let rootHalf = pitch * 0.325
        let squircleBoost: CGFloat = 0.045
        var pts: [CGPoint] = []
        for i in 0..<teeth {
            let c = CGFloat(i) * pitch - CGFloat.pi / 2
            let boost = 1.0 + squircleBoost * abs(sin(2 * c))
            pts.append(polar(gearCenter, rootRadius * boost, c - rootHalf))
            pts.append(polar(gearCenter, tipRadius * boost, c - tipHalf))
            pts.append(polar(gearCenter, tipRadius * boost, c + tipHalf))
            pts.append(polar(gearCenter, rootRadius * boost, c + rootHalf))
        }
        return roundedPolygon(pts, radius: cornerRadius)
    }

    private static func sleekSpannerPath(
        headRadius: CGFloat = 104,
        headY: CGFloat = -28,
        mouthHalfWidth: CGFloat = 38,
        mouthDepthFromCenter: CGFloat = 32,
        neckShaftHalfWidth: CGFloat = 36,
        baseShaftHalfWidth: CGFloat = 42,
        tailY: CGFloat = 240,
        jawTipRadius: CGFloat = 13
    ) -> CGPath {
        let path = CGMutablePath()
        let headCenter = CGPoint(x: 0, y: headY)
        let topDeltaY = sqrt(max(1, headRadius * headRadius - mouthHalfWidth * mouthHalfWidth))
        let tipRightAngle = atan2(-topDeltaY, mouthHalfWidth)
        let tipLeftAngle = atan2(-topDeltaY, -mouthHalfWidth)
        let neckAngleRight: CGFloat = 1.16
        let neckAngleLeft: CGFloat = CGFloat.pi - 1.16

        let rTipOuter = polar(headCenter, headRadius, tipRightAngle + 0.17)
        let rTipCtrl = CGPoint(x: mouthHalfWidth + 10, y: headY - topDeltaY + 10)
        let rMouthEntry = CGPoint(x: mouthHalfWidth, y: headY - topDeltaY + 30)
        let lMouthEntry = CGPoint(x: -mouthHalfWidth, y: headY - topDeltaY + 30)
        let lTipCtrl = CGPoint(x: -mouthHalfWidth - 10, y: headY - topDeltaY + 10)

        let rHeadJoin = polar(headCenter, headRadius, neckAngleRight)
        let lHeadJoin = polar(headCenter, headRadius, neckAngleLeft)
        let neckEndY = headY + headRadius + 46

        path.move(to: rTipOuter)
        path.addArc(center: headCenter, radius: headRadius, startAngle: tipRightAngle + 0.17, endAngle: neckAngleRight, clockwise: false)
        path.addQuadCurve(to: CGPoint(x: neckShaftHalfWidth, y: neckEndY), control: CGPoint(x: neckShaftHalfWidth, y: rHeadJoin.y + 22))
        path.addLine(to: CGPoint(x: baseShaftHalfWidth, y: tailY))
        path.addLine(to: CGPoint(x: -baseShaftHalfWidth, y: tailY))
        path.addLine(to: CGPoint(x: -neckShaftHalfWidth, y: neckEndY))
        path.addQuadCurve(to: lHeadJoin, control: CGPoint(x: -neckShaftHalfWidth, y: lHeadJoin.y + 22))
        path.addArc(center: headCenter, radius: headRadius, startAngle: neckAngleLeft, endAngle: tipLeftAngle - 0.17, clockwise: false)
        path.addQuadCurve(to: lMouthEntry, control: lTipCtrl)

        let mouthBottomY = headY + mouthDepthFromCenter
        let lBotCorner = CGPoint(x: -mouthHalfWidth, y: mouthBottomY - 12)
        let hexApex = CGPoint(x: 0, y: mouthBottomY + 14)
        let rBotCorner = CGPoint(x: mouthHalfWidth, y: mouthBottomY - 12)
        path.addLine(to: CGPoint(x: -mouthHalfWidth, y: mouthBottomY - 26))
        path.addArc(tangent1End: lBotCorner, tangent2End: hexApex, radius: jawTipRadius)
        path.addArc(tangent1End: hexApex, tangent2End: rBotCorner, radius: jawTipRadius)
        path.addArc(tangent1End: rBotCorner, tangent2End: rMouthEntry, radius: jawTipRadius)
        path.addLine(to: rMouthEntry)
        path.addQuadCurve(to: rTipOuter, control: rTipCtrl)
        path.closeSubpath()

        return path
    }

    private static func transformPath(_ path: CGPath, center: CGPoint, angle: CGFloat) -> CGPath {
        var t = CGAffineTransform.identity
        t = t.translatedBy(x: center.x, y: center.y)
        t = t.rotated(by: angle)
        return path.copy(using: &t)!
    }

    private static func fillSolid(_ ctx: CGContext, path: CGPath, color: NSColor) {
        ctx.saveGState()
        ctx.addPath(path)
        ctx.setFillColor(color.cgColor)
        ctx.fillPath()
        ctx.restoreGState()
    }

    private static func fillLinearGradient(
        _ ctx: CGContext,
        path: CGPath,
        colors: [NSColor],
        start: CGPoint,
        end: CGPoint
    ) {
        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        let cgColors = colors.map { $0.cgColor } as CFArray
        let grad = CGGradient(colorsSpace: srgb, colors: cgColors, locations: [0, 1])!
        ctx.drawLinearGradient(grad, start: start, end: end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        ctx.restoreGState()
    }

    private static func fillRadialGradient(
        _ ctx: CGContext,
        path: CGPath,
        colors: [NSColor],
        locations: [CGFloat],
        startCenter: CGPoint,
        startRadius: CGFloat,
        endCenter: CGPoint,
        endRadius: CGFloat
    ) {
        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        let cgColors = colors.map { $0.cgColor } as CFArray
        let grad = CGGradient(colorsSpace: srgb, colors: cgColors, locations: locations)!
        ctx.drawRadialGradient(
            grad,
            startCenter: startCenter,
            startRadius: startRadius,
            endCenter: endCenter,
            endRadius: endRadius,
            options: [.drawsAfterEndLocation]
        )
        ctx.restoreGState()
    }

    private static func strokePath(_ ctx: CGContext, path: CGPath, color: NSColor, lineWidth: CGFloat) {
        ctx.saveGState()
        ctx.addPath(path)
        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(lineWidth)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.strokePath()
        ctx.restoreGState()
    }

    private static func withShadow(
        _ ctx: CGContext,
        dx: CGFloat,
        dy: CGFloat,
        blur: CGFloat,
        scale: CGFloat,
        color: NSColor,
        _ body: () -> Void
    ) {
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: dx * scale, height: -dy * scale), blur: blur * scale, color: color.cgColor)
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        body()
        ctx.endTransparencyLayer()
        ctx.restoreGState()
    }
}

/// Reusable SwiftUI view rendering the Toolbox Fused Gear icon.
/// By default it automatically reflects the user's live preset and Supporter gold inlay;
/// pass an explicit `overridePreset` to render preview swatches in Settings.
struct ToolboxAppIconView: View {
    @ObservedObject private var configManager = ConfigManager.shared
    @ObservedObject private var supportState = SupportState.shared
    @Environment(\.colorScheme) private var colorScheme

    var size: CGFloat = 48
    var overridePreset: AppIconPreset? = nil
    var overrideSupporter: Bool? = nil
    var overrideInlayStyle: AppIconInlayStyle? = nil
    var overrideFollowsAppearance: Bool? = nil
    var applySupporterGating: Bool = true

    var body: some View {
        let preset = overridePreset ?? configManager.config.general.appIconPreset
        let isSupporter = overrideSupporter ?? supportState.isSupporterUnlocked
        let inlayStyle = overrideInlayStyle ?? configManager.config.general.appIconInlayStyle
        let followsAppearance = overrideFollowsAppearance
            ?? (overridePreset == nil ? configManager.config.general.appIconFollowsAppearance : false)
        // The renderer's 1024 canvas carries 100px of macOS squircle padding around the
        // 824px tile, and the Image below is laid out at size * (1024 / 824). Size the
        // bitmap to that drawn frame at 2x so the icon stays pixel-crisp on Retina.
        let renderPx = max(64, Int((size * (1024.0 / 824.0) * 2.0).rounded()))
        let nsImage = ToolboxIconRenderer.cachedAppIcon(
            preset: preset,
            isSupporter: isSupporter,
            inlayStyle: inlayStyle,
            followsAppearance: followsAppearance,
            isDarkAppearance: colorScheme == .dark,
            applySupporterGating: applySupporterGating,
            pixelSize: renderPx
        )
        // The rendered 1024 canvas has 100px macOS squircle padding around the 824px tile,
        // so scaling slightly by 1024/824 fills the requested visual `size` cleanly in SwiftUI headers.
        Image(nsImage: nsImage)
            .resizable()
            .interpolation(.high)
            .frame(width: size * (1024.0 / 824.0), height: size * (1024.0 / 824.0))
            .frame(width: size, height: size)
    }
}
