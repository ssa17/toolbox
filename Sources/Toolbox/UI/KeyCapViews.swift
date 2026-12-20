import AppKit
import SwiftUI

// Shared key-cap components: animated key caps, the floating large recording HUD,
// and the key-cap shortcut recorder. Used app-wide through `ShortcutPill` and
// `ShortcutRecorderView`.

/// Tiny observable holder: this project cannot use the `@State` macro (CommandLineTools builds).
@MainActor
final class KeyCapStateBox<Value>: ObservableObject {
    @Published var value: Value
    init(_ value: Value) { self.value = value }
}

@MainActor
final class KeyCapWaveState: ObservableObject {
    @Published var pressedIndices = Set<Int>()
    var generation: UInt64 = 0
}

/// Visual tone for physical key caps: keeps legends crisp white on dark graphite faces
/// and uses border/glow accents instead of washing the whole key in color.
enum KeyCapTone: Equatable {
    case neutral
    case active(Color)
    case saved
    case rejected
}

enum KeyCapSize {
    case small
    case regular
    case large

    var faceHeight: CGFloat {
        switch self {
        case .small: return 17
        case .regular: return 21
        case .large: return 36
        }
    }

    var depth: CGFloat {
        switch self {
        case .small: return 1.5
        case .regular: return 2.5
        case .large: return 4
        }
    }

    var minWidth: CGFloat {
        switch self {
        case .small: return 17
        case .regular: return 21
        case .large: return 36
        }
    }

    var fontSize: CGFloat {
        switch self {
        case .small: return 10.5
        case .regular: return 12
        case .large: return 21
        }
    }

    var wordPadding: CGFloat {
        switch self {
        case .small: return 4.5
        case .regular: return 6
        case .large: return 11
        }
    }

    var cornerRadius: CGFloat {
        switch self {
        case .small: return 4
        case .regular: return 5
        case .large: return 8
        }
    }

    var spacing: CGFloat {
        switch self {
        case .small: return 3
        case .regular: return 4
        case .large: return 6
        }
    }
}

/// One physical-looking key: an opaque elevated dark charcoal face sitting on a solid
/// dark edge. Pressing snaps the face down onto the edge with asymmetric spring physics.
struct KeyCap: View {
    let label: String
    var size: KeyCapSize = .regular
    var isPressed: Bool = false
    var tone: KeyCapTone = .neutral

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size.cornerRadius, style: .continuous)
        let edgeColor = Color(white: 0.05)

        let topFace = isPressed ? Color(white: 0.19) : Color(white: 0.23)
        let bottomFace = isPressed ? Color(white: 0.13) : Color(white: 0.15)
        let faceSheen = toneSheenColor
        let borderStyle = toneBorderStyle
        let outerGlow = toneOuterGlow

        Text(label)
            .toolboxFont(.system(size: size.fontSize, weight: .semibold, design: .rounded))
            .foregroundStyle(Color.white.opacity(0.95))
            .lineLimit(1)
            .padding(.horizontal, label.count > 1 ? size.wordPadding : 0)
            .frame(minWidth: size.minWidth, minHeight: size.faceHeight, maxHeight: size.faceHeight)
            .background(
                shape.fill(
                    LinearGradient(
                        colors: [topFace, bottomFace],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            )
            .background(shape.fill(faceSheen))
            .overlay(
                shape.strokeBorder(borderStyle.color, lineWidth: borderStyle.width)
            )
            // The edge stays put; the face travels down onto it when pressed.
            .background(shape.fill(edgeColor).offset(y: isPressed ? 0 : size.depth))
            .scaleEffect(isPressed ? 0.97 : 1.0)
            .offset(y: isPressed ? size.depth : 0)
            .padding(.bottom, size.depth)
            .shadow(
                color: outerGlow.color,
                radius: outerGlow.radius,
                x: 0,
                y: outerGlow.y
            )
            .shadow(
                color: .black.opacity(isPressed ? 0.14 : 0.36),
                radius: isPressed ? 0.5 : (size == .large ? 2.5 : 1.5),
                x: 0,
                y: isPressed ? 0.5 : (size == .large ? 2 : 1.5)
            )
            .fixedSize()
            .animation(
                reduceMotion
                    ? nil
                    : (isPressed
                        ? .spring(response: 0.10, dampingFraction: 0.90)
                        : .spring(response: 0.20, dampingFraction: 0.68)),
                value: isPressed
            )
    }

    private var toneSheenColor: Color {
        switch tone {
        case .neutral, .active:
            return .clear
        case .saved:
            return Color.green.opacity(0.16)
        case .rejected:
            return Color.toolboxWarning.opacity(0.18)
        }
    }

    private var toneBorderStyle: (color: Color, width: CGFloat) {
        switch tone {
        case .neutral:
            return (Color.white.opacity(0.22), size == .large ? 1 : 0.75)
        case .active(let color):
            return (ToolboxTheme.readableAccentText(for: color).opacity(0.90), 1.25)
        case .saved:
            return (Color.green.opacity(0.88), 1.25)
        case .rejected:
            return (Color.toolboxWarning.opacity(0.90), 1.25)
        }
    }

    private var toneOuterGlow: (color: Color, radius: CGFloat, y: CGFloat) {
        switch tone {
        case .active(let color):
            return (color.opacity(0.28), size == .large ? 6 : 3, 1)
        case .saved:
            return (Color.green.opacity(0.26), size == .large ? 6 : 3, 1)
        case .rejected:
            return (Color.toolboxWarning.opacity(0.28), size == .large ? 6 : 3, 1)
        case .neutral:
            return (.clear, 0, 0)
        }
    }
}

/// Neutral dashed placeholder for the key the recorder is still waiting for.
struct GhostKeyCap: View {
    var size: KeyCapSize = .regular

    @StateObject private var breathe = KeyCapStateBox(false)
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let opacity = reduceMotion ? 0.48 : (breathe.value ? 0.62 : 0.30)
        let lineWidth: CGFloat = size == .large ? 1.5 : 1
        let dash: [CGFloat] = size == .large ? [5, 3.5] : [3, 2.5]

        RoundedRectangle(cornerRadius: size.cornerRadius, style: .continuous)
            .strokeBorder(
                Color.white.opacity(opacity),
                style: StrokeStyle(lineWidth: lineWidth, dash: dash)
            )
            .frame(width: size.minWidth, height: size.faceHeight)
            .padding(.bottom, size.depth)
            .onAppear {
                updateBreathing()
            }
            .onChange(of: reduceMotion) { _, _ in
                updateBreathing()
            }
    }

    private func updateBreathing() {
        if reduceMotion {
            breathe.value = false
            return
        }
        breathe.value = false
        withAnimation(.easeInOut(duration: 1.05).repeatForever(autoreverses: true)) {
            breathe.value = true
        }
    }
}

/// A row of key caps. Caps spring in when they appear (held modifiers while recording),
/// and `waveTrigger` plays a cancellable left-to-right press wave.
struct KeyCapRow: View {
    let tokens: [String]
    var size: KeyCapSize = .regular
    var allPressed: Bool = false
    var tone: KeyCapTone = .neutral
    var showsGhost: Bool = false
    var waveTrigger: Int = 0

    @StateObject private var waveState = KeyCapWaveState()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(
        shortcut: ShortcutSpec,
        size: KeyCapSize = .regular,
        allPressed: Bool = false,
        tone: KeyCapTone = .neutral,
        waveTrigger: Int = 0
    ) {
        self.tokens = shortcut.tokens
        self.size = size
        self.allPressed = allPressed
        self.tone = tone
        self.waveTrigger = waveTrigger
    }

    init(
        tokens: [String],
        size: KeyCapSize = .regular,
        allPressed: Bool = false,
        tone: KeyCapTone = .neutral,
        showsGhost: Bool = false,
        waveTrigger: Int = 0
    ) {
        self.tokens = tokens
        self.size = size
        self.allPressed = allPressed
        self.tone = tone
        self.showsGhost = showsGhost
        self.waveTrigger = waveTrigger
    }

    init(
        text: String,
        size: KeyCapSize = .regular,
        allPressed: Bool = false,
        tone: KeyCapTone = .neutral,
        waveTrigger: Int = 0
    ) {
        self.tokens = text
            .split(separator: " ")
            .map(String.init)
        self.size = size
        self.allPressed = allPressed
        self.tone = tone
        self.waveTrigger = waveTrigger
    }

    var body: some View {
        HStack(spacing: size.spacing) {
            ForEach(Array(tokens.enumerated()), id: \.offset) { index, token in
                KeyCap(
                    label: token,
                    size: size,
                    isPressed: allPressed || waveState.pressedIndices.contains(index),
                    tone: tone
                )
                .transition(
                    reduceMotion
                        ? .identity
                        : .asymmetric(
                            insertion: .scale(scale: 0.76, anchor: .bottom)
                                .combined(with: .opacity)
                                .combined(with: .offset(y: 4)),
                            removal: .scale(scale: 0.82).combined(with: .opacity)
                        )
                )
            }
            if showsGhost {
                GhostKeyCap(size: size)
                    .transition(reduceMotion ? .identity : .opacity)
            }
        }
        .animation(reduceMotion ? nil : .spring(response: 0.26, dampingFraction: 0.74), value: tokens)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: showsGhost)
        .onChange(of: tokens) { _, _ in
            waveState.generation &+= 1
            waveState.pressedIndices.removeAll()
        }
        .onChange(of: waveTrigger) { _, _ in
            playWave()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tokens.joined(separator: " "))
    }

    private func playWave() {
        waveState.generation &+= 1
        let gen = waveState.generation
        waveState.pressedIndices.removeAll()
        guard !reduceMotion else { return }
        for index in tokens.indices {
            let downDelay = Double(index) * 0.05
            DispatchQueue.main.asyncAfter(deadline: .now() + downDelay) {
                guard waveState.generation == gen else { return }
                waveState.pressedIndices.insert(index)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + downDelay + 0.13) {
                guard waveState.generation == gen else { return }
                waveState.pressedIndices.remove(index)
            }
        }
    }
}

/// Steady accent border with a softly breathing outer halo while recording.
struct RecordingGlow: View {
    let color: Color
    let cornerRadius: CGFloat

    @StateObject private var pulse = KeyCapStateBox(false)
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let haloOpacity = reduceMotion ? 0.26 : (pulse.value ? 0.34 : 0.14)
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .strokeBorder(color.opacity(haloOpacity), lineWidth: 3.5)
            .padding(-3)
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius - 3, style: .continuous)
                    .strokeBorder(color.opacity(0.85), lineWidth: 1.5)
            )
            .onAppear {
                updatePulse()
            }
            .onChange(of: reduceMotion) { _, _ in
                updatePulse()
            }
            .allowsHitTesting(false)
    }

    private func updatePulse() {
        if reduceMotion {
            pulse.value = false
            return
        }
        pulse.value = false
        withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true)) {
            pulse.value = true
        }
    }
}

/// Shared glitch-free impulse shake driver: interrupting mid-shake smoothly redirects
/// from the current offset and always settles back at 0.
@MainActor
func runShakeSequence(
    amplitude: CGFloat,
    generation: UInt64,
    currentGeneration: @escaping @MainActor @Sendable () -> UInt64,
    apply: @escaping @MainActor @Sendable (CGFloat) -> Void
) {
    let beats: [(TimeInterval, CGFloat)] = [
        (0.000, amplitude),
        (0.060, -amplitude * 0.78),
        (0.120, amplitude * 0.45),
        (0.180, -amplitude * 0.18),
        (0.235, 0)
    ]
    for (delay, target) in beats {
        let fire: @MainActor @Sendable () -> Void = {
            guard currentGeneration() == generation else { return }
            withAnimation(.spring(response: 0.11, dampingFraction: 0.72)) {
                apply(target)
            }
        }
        if delay == 0 {
            fire()
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: fire)
        }
    }
}
