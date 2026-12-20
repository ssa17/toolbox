import Combine
import SwiftUI

/// Why the PIN prompt is showing an error, if it is.
enum DeveloperPinPromptError: Equatable {
    case wrongPin(remaining: Int)
    case lockedOut(seconds: Int)

    var message: String {
        switch self {
        case .wrongPin(let remaining):
            return remaining == 1
                ? "Wrong PIN. 1 try left before a short wait."
                : "Wrong PIN. \(remaining) tries left."
        case .lockedOut(let seconds):
            return "Too many tries. Try again in \(seconds)s."
        }
    }

    var symbol: String {
        switch self {
        case .wrongPin: return "exclamationmark.triangle.fill"
        case .lockedOut: return "clock.badge.exclamationmark"
        }
    }

    var tint: Color {
        switch self {
        case .wrongPin: return .toolboxDanger
        case .lockedOut: return .toolboxWarning
        }
    }
}

enum DeveloperPinPromptSummary {
    static let title = "Unlock Developer Tools"
    static let subtitle = "Enter the PIN to open simulations and diagnostics."
    static let placeholder = "PIN"
    static let cancel = "Cancel"
    static let unlock = "Unlock"
}

@MainActor
private final class DeveloperPinPromptState: ObservableObject {
    @Published var pinText: String = ""
    @Published var error: DeveloperPinPromptError?
    @Published var lockoutRemainingSeconds: Int = 0
    /// Goes up on every rejected PIN; drives the shake.
    @Published var rejections = 0

    func refreshLockout(from manager: DeveloperModeManager) {
        let remaining = manager.remainingLockoutSeconds()
        lockoutRemainingSeconds = remaining
        if remaining > 0 {
            error = .lockedOut(seconds: remaining)
        } else if case .lockedOut = error {
            error = nil
        }
    }
}

struct DeveloperPinPromptView: View {
    @ObservedObject private var developerMode = DeveloperModeManager.shared
    @StateObject private var state = DeveloperPinPromptState()
    @FocusState private var isPinFieldFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let onUnlocked: () -> Void
    let onCancel: () -> Void

    private let lockoutTicker = Timer.publish(every: 0.5, on: .main, in: .common).autoconnect()

    private var canSubmit: Bool { !state.pinText.isEmpty && state.lockoutRemainingSeconds == 0 }

    var body: some View {
        ToolboxDialog(
            icon: .symbol("lock.shield.fill"),
            tint: .toolboxDeveloper,
            title: DeveloperPinPromptSummary.title,
            subtitle: DeveloperPinPromptSummary.subtitle,
            width: 380,
            onClose: onCancel
        ) {
            VStack(alignment: .leading, spacing: 8) {
                pinField
                    .toolboxShake(trigger: state.rejections)

                if let error = state.error {
                    Label(error.message, systemImage: error.symbol)
                        .toolboxFont(.caption)
                        .foregroundStyle(ToolboxTheme.readableAccentText(for: error.tint))
                        .transition(.opacity)
                }
            }
            .animation(ToolboxMotion.animation(ToolboxMotion.fast, reduceMotion: reduceMotion), value: state.error)
        } footer: {
            Button(DeveloperPinPromptSummary.cancel, action: onCancel)
                .buttonStyle(.toolboxSecondary)
                .keyboardShortcut(.cancelAction)
                .pointerCursor()

            Button(DeveloperPinPromptSummary.unlock, action: submit)
                .buttonStyle(.toolboxProminent(.purple))
                .keyboardShortcut(.defaultAction)
                .disabled(!canSubmit)
                .help(canSubmit ? "Unlock Developer Tools" : "Enter the PIN first")
                .pointerCursor(canSubmit)
        }
        .onAppear {
            state.refreshLockout(from: developerMode)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                isPinFieldFocused = true
            }
        }
        .onReceive(lockoutTicker) { _ in
            if state.lockoutRemainingSeconds > 0 || developerMode.pinLockoutUntil != nil {
                state.refreshLockout(from: developerMode)
                if state.lockoutRemainingSeconds == 0 {
                    isPinFieldFocused = true
                }
            }
        }
    }

    /// Secure field drawn like `ToolboxTextField`.
    private var pinField: some View {
        let shape = RoundedRectangle(cornerRadius: 7.5, style: .continuous)
        let accent = ToolboxTheme.readableAccentText(for: .toolboxDeveloper)
        let isError: Bool = {
            if case .wrongPin = state.error { return true }
            return false
        }()

        return HStack(spacing: 8) {
            Image(systemName: "key.fill")
                .toolboxFont(.system(size: 11.5, weight: .medium))
                .foregroundStyle(isPinFieldFocused ? accent : .secondary)
            SecureField(DeveloperPinPromptSummary.placeholder, text: $state.pinText)
                .textFieldStyle(.plain)
                .toolboxFont(.system(.title3, design: .monospaced).weight(.medium))
                .focused($isPinFieldFocused)
                .disabled(state.lockoutRemainingSeconds > 0)
                .onSubmit(submit)
                .onChange(of: state.pinText) { _, newValue in
                    let digitsOnly = newValue.filter(\.isNumber)
                    if digitsOnly != newValue {
                        state.pinText = digitsOnly
                    }
                    if case .wrongPin = state.error, !newValue.isEmpty {
                        state.error = nil
                    }
                }
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 38)
        .background(
            shape
                .fill(Color.black.opacity(0.26))
                .overlay(shape.fill(Color.primary.opacity(isPinFieldFocused ? 0.045 : 0.025)))
        )
        .overlay(
            shape.strokeBorder(
                isError
                    ? ToolboxTheme.readableAccentText(for: .toolboxDanger).opacity(0.8)
                    : (isPinFieldFocused ? accent.opacity(0.75) : Color.primary.opacity(0.14)),
                lineWidth: isPinFieldFocused || isError ? 1.25 : 1
            )
        )
        .opacity(state.lockoutRemainingSeconds > 0 ? 0.6 : 1)
    }

    private func submit() {
        let candidate = state.pinText
        guard !candidate.isEmpty else { return }

        switch developerMode.submitPIN(candidate) {
        case .unlocked:
            state.pinText = ""
            state.error = nil
            onUnlocked()
        case .wrongPin(let remaining):
            state.pinText = ""
            state.error = .wrongPin(remaining: remaining)
            state.rejections += 1
            isPinFieldFocused = true
        case .lockedOut(let seconds):
            state.pinText = ""
            state.lockoutRemainingSeconds = seconds
            state.error = .lockedOut(seconds: seconds)
            state.rejections += 1
        }
    }
}
