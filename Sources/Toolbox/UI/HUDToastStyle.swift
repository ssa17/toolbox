import AppKit
import SwiftUI

/// Visual styles for toasts. People pick from `offeredInSettings` (Settings › Toasts);
/// Developer › Toasts can try every style. Raw values are stored in config.json.
enum HUDToastStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case classic
    case glass
    case tintedGlass = "tinted_glass"
    case rim
    case rimSweep = "rim_sweep"
    case rimPulse = "rim_pulse"
    case tinted
    case solid
    case minimal
    case island

    /// The look new installs get.
    static let defaultStyle: HUDToastStyle = .island

    /// The styles Settings offers, in order. The rest stay Developer-only candidates.
    static let offeredInSettings: [HUDToastStyle] = [.island, .glass, .tintedGlass, .rim, .rimSweep, .rimPulse, .tinted]

    var isOfferedInSettings: Bool { Self.offeredInSettings.contains(self) }

    var id: String { rawValue }

    var title: String {
        switch self {
        case .classic: return "Classic"
        case .glass: return "Glass"
        case .tintedGlass: return "Tinted glass"
        case .rim: return "Rim light"
        case .rimSweep: return "Rim sweep"
        case .rimPulse: return "Rim pulse"
        case .solid: return "Solid"
        case .tinted: return "Tinted"
        case .minimal: return "Minimal"
        case .island: return "Island"
        }
    }

    var summary: String {
        switch self {
        case .classic: return "Frosted capsule, soft icon circle."
        case .glass: return "Clear frosted glass with a lit top edge."
        case .tintedGlass: return "Frosted glass with a light colour wash."
        case .rim: return "A coloured edge that grows out from the middle."
        case .rimSweep: return "A light runs around the coloured edge."
        case .rimPulse: return "The coloured edge gently breathes."
        case .solid: return "Opaque raised card, plain coloured icon."
        case .tinted: return "Washed in the tone's colour."
        case .minimal: return "Compact capsule with a status dot."
        case .island: return "Grows out of the notch at the top."
        }
    }

    enum IconTreatment: Equatable {
        case softCircle
        case plain
        case filledCircle
        case dot
    }

    var iconTreatment: IconTreatment {
        switch self {
        case .classic, .glass, .tintedGlass: return .softCircle
        case .solid, .rim, .rimSweep, .rimPulse: return .plain
        case .tinted, .island: return .filledCircle
        case .minimal: return .dot
        }
    }

    /// Pill height with a title only, and with a subtitle (before text-size scaling).
    var pillHeight: CGFloat {
        switch self {
        case .minimal: return 34
        case .island: return 46
        default: return 44
        }
    }

    var subtitlePillHeight: CGFloat {
        switch self {
        case .minimal: return 44
        case .island: return 54
        default: return 52
        }
    }

    var horizontalPadding: CGFloat {
        switch self {
        case .minimal: return 13
        case .island: return 18
        default: return 16
        }
    }

    /// Styles whose edge moves while the toast is up (still with Reduce Motion).
    var isAnimated: Bool {
        switch self {
        case .rim, .rimSweep, .rimPulse: return true
        default: return false
        }
    }

    /// The island sits at the notch, so placement doesn't apply.
    var ignoresPlacement: Bool { self == .island }

    var titleWeight: Font.Weight {
        self == .minimal ? .medium : .semibold
    }

    /// Capsule pills, or rounded rectangles for the card-like styles.
    nonisolated func cornerRadius(layout: HUDToastLayout, height: CGFloat) -> CGFloat {
        switch (layout, self) {
        case (.pill, .solid): return min(12, height / 2)
        case (.pill, _): return height / 2
        case (.card, .island): return 20
        case (.card, .solid): return 12
        case (.card, _): return 14
        }
    }

    /// Morphs from a true circle (`min(width, height) / 2`) when square to the style's
    /// resting corner radius as the toast widens into a pill or card.
    nonisolated func cornerRadius(layout: HUDToastLayout, size: CGSize) -> CGFloat {
        let target = cornerRadius(layout: layout, height: size.height)
        let circle = min(size.width, size.height) / 2
        guard circle > target, size.height > 0 else { return min(target, circle) }
        let aspect = size.width / size.height
        let progress = min(max((aspect - 1.0) / 1.0, 0), 1)
        return circle + (target - circle) * progress
    }
}

/// Where toasts appear on the display you're working on.
enum HUDToastPlacement: String, Codable, CaseIterable, Identifiable, Sendable {
    case underMenuBar = "under_menu_bar"
    case high
    case standard
    case upperThird = "upper_third"
    case topRight = "top_right"
    case bottom

    /// Where new installs show toasts.
    static let defaultPlacement: HUDToastPlacement = .high

    /// The positions Settings offers, in order.
    static let offeredInSettings: [HUDToastPlacement] = [.underMenuBar, .high, .standard, .topRight, .bottom]

    var id: String { rawValue }

    var title: String {
        switch self {
        case .underMenuBar: return "Under menu bar"
        case .high: return "High"
        case .standard: return "Standard"
        case .upperThird: return "Upper third"
        case .topRight: return "Top right"
        case .bottom: return "Bottom"
        }
    }

    var summary: String {
        switch self {
        case .underMenuBar: return "Almost touching the menu bar."
        case .high: return "Just below the menu bar."
        case .standard: return "80 pt down, centred."
        case .upperThird: return "A fifth of the way down."
        case .topRight: return "Corner, where macOS notifications appear."
        case .bottom: return "Above the Dock, like the volume HUD."
        }
    }

    /// Bottom toasts rise in and sink out; the rest drop in and lift out.
    var entersFromBelow: Bool { self == .bottom }

    static let edgeGap: CGFloat = 6
    static let highGap: CGFloat = 24
    static let cornerMargin: CGFloat = 14
    static let bottomGap: CGFloat = 96

    /// The toast's frame inside a display's visible frame (which already excludes the menu
    /// bar and Dock). Widths clamp to the side margins; origins are pixel-rounded.
    nonisolated func frame(forSize size: NSSize, inVisibleFrame visible: NSRect) -> NSRect {
        let margin = HUDToastPlacement.marginForClamp
        let available = max(0, visible.width - margin * 2)
        let width = available > 0 ? min(size.width, available) : size.width
        let centredX = round(visible.midX - width / 2)
        func top(_ gap: CGFloat) -> CGFloat { round(visible.maxY - size.height - gap) }
        switch self {
        case .underMenuBar:
            return NSRect(x: centredX, y: top(Self.edgeGap), width: width, height: size.height)
        case .high:
            return NSRect(x: centredX, y: top(Self.highGap), width: width, height: size.height)
        case .standard:
            return NSRect(x: centredX, y: top(80), width: width, height: size.height)
        case .upperThird:
            return NSRect(x: centredX, y: top(round(visible.height * 0.2)), width: width, height: size.height)
        case .topRight:
            let x = round(visible.maxX - Self.cornerMargin - width)
            return NSRect(x: max(visible.minX + margin, x), y: top(Self.cornerMargin), width: width, height: size.height)
        case .bottom:
            return NSRect(x: centredX, y: round(visible.minY + Self.bottomGap), width: width, height: size.height)
        }
    }

    /// Matches `HUDToast.screenHorizontalMargin`.
    nonisolated static let marginForClamp: CGFloat = 16
}

/// Developer › Toasts overrides of the style and placement people choose in Settings, so a
/// candidate can be lived with before it ships. Overrides apply only while Developer Tools
/// is unlocked; saved between launches, except in test and snapshot runs.
@MainActor
final class HUDToastLab: ObservableObject {
    static let shared = HUDToastLab(defaults: ToolboxMotion.isAutomatedRun ? nil : .standard)
    static let styleKey = "toast.lab.styleOverride"
    static let placementKey = "toast.lab.placementOverride"

    @Published var styleOverride: HUDToastStyle? {
        didSet { save(styleOverride?.rawValue, Self.styleKey) }
    }

    @Published var placementOverride: HUDToastPlacement? {
        didSet { save(placementOverride?.rawValue, Self.placementKey) }
    }

    private let defaults: UserDefaults?

    init(defaults: UserDefaults?) {
        self.defaults = defaults
        styleOverride = defaults?.string(forKey: Self.styleKey).flatMap(HUDToastStyle.init(rawValue:))
        placementOverride = defaults?.string(forKey: Self.placementKey).flatMap(HUDToastPlacement.init(rawValue:))
    }

    private func save(_ value: String?, _ key: String) {
        if let value { defaults?.set(value, forKey: key) } else { defaults?.removeObject(forKey: key) }
    }

    /// The person's choice in Settings.
    var settingsStyle: HUDToastStyle { ConfigManager.shared.config.general.toastStyle }
    var settingsPlacement: HUDToastPlacement { ConfigManager.shared.config.general.toastPlacement }
    /// What the island does without a notch; Settings only, no override.
    var effectiveIslandFallback: HUDToastIslandFallback { ConfigManager.shared.config.general.toastIslandWithoutNotch }

    /// Treat every screen as having no notch, to try the fallbacks on a MacBook. In memory
    /// only, and only while Developer Tools is unlocked.
    @Published var pretendNoNotchRequested = false

    var pretendNoNotch: Bool { pretendNoNotchRequested && overridesActive }

    private var overridesActive: Bool { DeveloperModeManager.shared.isUnlocked }

    /// What toasts use right now.
    var effectiveStyle: HUDToastStyle {
        (overridesActive ? styleOverride : nil) ?? settingsStyle
    }

    var effectivePlacement: HUDToastPlacement {
        (overridesActive ? placementOverride : nil) ?? settingsPlacement
    }

    /// True when the lab overrides Settings.
    var isCustomized: Bool {
        styleOverride != nil || placementOverride != nil || pretendNoNotchRequested
    }

    func reset() {
        styleOverride = nil
        placementOverride = nil
        pretendNoNotchRequested = false
    }
}

// MARK: - Chrome

/// An animatable rounded rectangle so Core Animation smoothly interpolates corner radius
/// from a circle to a pill or card without waiting on `GeometryReader`.
struct HUDToastRoundedShape: InsettableShape {
    var cornerRadius: CGFloat
    var insetAmount: CGFloat = 0

    var animatableData: CGFloat {
        get { cornerRadius }
        set { cornerRadius = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let insetRect = rect.insetBy(dx: insetAmount, dy: insetAmount)
        let r = max(0, min(cornerRadius - insetAmount, insetRect.width / 2, insetRect.height / 2))
        return RoundedRectangle(cornerRadius: r, style: .circular).path(in: insetRect)
    }

    func inset(by amount: CGFloat) -> HUDToastRoundedShape {
        var copy = self
        copy.insetAmount += amount
        return copy
    }
}

/// The toast's background, border and clip for a style. Tinted styles take the tone's colour.
struct HUDToastChrome: ViewModifier {
    let layout: HUDToastLayout
    let style: HUDToastStyle
    let tone: HUDToastTone
    /// When the toast appeared; animated rims run from here.
    var since: Date = .distantPast
    /// Explicit animated corner radius for live toasts (bypasses `GeometryReader`).
    var cornerRadius: CGFloat? = nil

    func body(content: Content) -> some View {
        if let cornerRadius {
            content
                .background {
                    background(radius: cornerRadius)
                }
                .clipShape(HUDToastRoundedShape(cornerRadius: cornerRadius))
        } else {
            content
                .background {
                    GeometryReader { geo in
                        background(radius: style.cornerRadius(layout: layout, size: geo.size))
                    }
                }
                .clipShape(ToastClipShape(layout: layout, style: style))
        }
    }

    private static let solidFill = Color(red: 0.135, green: 0.14, blue: 0.155)

    @ViewBuilder
    private func background(radius: CGFloat) -> some View {
        let shape = HUDToastRoundedShape(cornerRadius: radius)
        let color = tone.color
        switch style {
        case .classic:
            shape.fill(.ultraThickMaterial)
                .overlay(shape.strokeBorder(Color.primary.opacity(0.14), lineWidth: 1))
        case .glass:
            shape.fill(.ultraThinMaterial)
                .overlay(shape.fill(Color.white.opacity(0.05)))
                .overlay(
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [Color.white.opacity(0.5), Color.white.opacity(0.06)],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 1
                    )
                )
        case .tintedGlass:
            shape.fill(.ultraThinMaterial)
                .overlay(
                    shape.fill(
                        LinearGradient(
                            colors: [color.opacity(0.24), color.opacity(0.06)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                )
                .overlay(
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [Color.white.opacity(0.5), color.opacity(0.28)],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 1
                    )
                )
        case .rim, .rimSweep, .rimPulse:
            shape.fill(.ultraThinMaterial)
                .overlay(shape.fill(Color.white.opacity(0.04)))
                .overlay(HUDToastRim(style: style, color: color, radius: radius, since: since))
        case .solid:
            shape.fill(Self.solidFill)
                .overlay(shape.strokeBorder(Color.white.opacity(0.09), lineWidth: 1))
        case .tinted:
            shape.fill(.ultraThickMaterial)
                .overlay(
                    shape.fill(
                        LinearGradient(
                            colors: [color.opacity(0.34), color.opacity(0.12)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                )
                .overlay(shape.strokeBorder(color.opacity(0.5), lineWidth: 1))
        case .minimal:
            shape.fill(.regularMaterial)
                .overlay(shape.strokeBorder(Color.primary.opacity(0.10), lineWidth: 1))
        case .island:
            shape.fill(Color.black)
                .overlay(shape.strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
        }
    }
}

/// Clips to the same radius as the background.
private struct ToastClipShape: Shape {
    let layout: HUDToastLayout
    let style: HUDToastStyle

    func path(in rect: CGRect) -> Path {
        let radius = style.cornerRadius(layout: layout, size: rect.size)
        return RoundedRectangle(cornerRadius: radius, style: .circular).path(in: rect)
    }
}

extension View {
    func hudToastChrome(
        _ layout: HUDToastLayout,
        style: HUDToastStyle,
        tone: HUDToastTone,
        since: Date = .distantPast,
        cornerRadius: CGFloat? = nil
    ) -> some View {
        modifier(HUDToastChrome(layout: layout, style: style, tone: tone, since: since, cornerRadius: cornerRadius))
    }
}
