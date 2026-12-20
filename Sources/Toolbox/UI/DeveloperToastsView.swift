import SwiftUI

/// How long a previewed toast stays up. `auto` uses the toast's own reading-time rule.
enum DeveloperToastTiming: String, CaseIterable, Identifiable, Sendable {
    case auto
    case short
    case long

    var id: String { rawValue }

    var label: String {
        switch self {
        case .auto: return "Auto"
        case .short: return "2 s"
        case .long: return "5 s"
        }
    }

    /// nil lets `HUDToast` pick from tone and text length.
    var duration: TimeInterval? {
        switch self {
        case .auto: return nil
        case .short: return 2
        case .long: return 5
        }
    }
}

@MainActor
private final class DeveloperToastsUIState: ObservableObject {
    @Published var preset: ToastPreviewPreset = .success
    @Published var timing: DeveloperToastTiming = .auto
    @Published var runningSequence: String?
    private var task: Task<Void, Never>?

    func run(_ name: String, _ steps: [(delay: TimeInterval, step: @MainActor () -> Void)]) {
        cancel()
        runningSequence = name
        task = Task { @MainActor [weak self] in
            for item in steps {
                if item.delay > 0 {
                    try? await Task.sleep(nanoseconds: UInt64(item.delay * 1_000_000_000))
                }
                if Task.isCancelled { return }
                item.step()
            }
            self?.runningSequence = nil
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
        runningSequence = nil
    }
}

/// Developer › Interface › Toasts: try every tone, the action card, timing and sequences.
struct DeveloperToastsView: View {
    @ObservedObject private var developerMode = DeveloperModeManager.shared
    @StateObject private var state = DeveloperToastsUIState()

    private var toast: HUDToast { .shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            DeveloperToastLabView()
            trySection
            actionCardSection
            sequencesSection
            edgeCasesSection
        }
        .onDisappear { state.cancel() }
    }

    // MARK: Try a toast

    private var trySection: some View {
        FeatureSection("Try a toast", subtitle: "Any tone, your own text.") {
            SettingRow("Tone", subtitle: "Colour and fallback icon.") {
                ToolboxChipPicker(
                    "Toast tone",
                    selection: $state.preset,
                    options: ToastPreviewPreset.allCases.map { ToolboxChipOption($0.label, value: $0) },
                    accentColor: .toolboxDeveloper
                )
            }

            Divider()

            SettingRow("Timing", subtitle: "Auto follows tone and text length.") {
                ToolboxSegmentedControl(
                    options: DeveloperToastTiming.allCases,
                    selection: $state.timing,
                    label: \.label
                )
                .fixedSize()
            }

            Divider()

            HStack(spacing: 8) {
                ToolboxTextField(
                    placeholder: "Toast message",
                    text: $developerMode.toastPreviewMessage,
                    symbolName: "text.bubble"
                )
                Button("Dismiss") {
                    state.cancel()
                    toast.dismiss()
                }
                .buttonStyle(.toolboxSecondary)
                .help("Hide the current toast")
                .pointerCursor()

                Button("Show toast") {
                    state.cancel()
                    let message = developerMode.toastPreviewMessage.trimmingCharacters(in: .whitespacesAndNewlines)
                    toast.show(
                        title: message.isEmpty ? state.preset.defaultMessage : message,
                        symbol: state.preset.symbol,
                        tone: state.preset.tone,
                        duration: state.timing.duration
                    )
                }
                .buttonStyle(.toolboxProminent(.purple))
                .help("Show it at the top of your current display")
                .pointerCursor()
            }
            .onChange(of: state.preset) { _, newPreset in
                let current = developerMode.toastPreviewMessage
                let isDefaultText = current.isEmpty
                    || current == "Simulated action completed"
                    || ToastPreviewPreset.allCases.contains(where: { $0.defaultMessage == current })
                if isDefaultText {
                    developerMode.toastPreviewMessage = newPreset.defaultMessage
                }
            }
        }
    }

    // MARK: Action card

    private var actionCardSection: some View {
        FeatureSection("Action card", subtitle: "Clickable toasts; hover pauses them.") {
            SettingRow("Safe button", subtitle: "Its button just confirms it ran.") {
                Button("Show card") {
                    state.cancel()
                    toast.show(
                        title: "Copied",
                        subtitle: "Auto-paste needs Accessibility.",
                        symbol: "doc.on.clipboard",
                        tone: .permission,
                        action: HUDToastAction(title: "Turn on") {
                            HUDToast.shared.show(title: "Button pressed", tone: .success)
                        }
                    )
                }
                .buttonStyle(.toolboxSecondary)
                .help("A permission card whose button is harmless")
                .pointerCursor()
            }

            Divider()

            SettingRow("Real button", subtitle: "Opens Accessibility with the drag card.") {
                Button("Show card") {
                    state.cancel()
                    toast.show(
                        title: "Snapping needs Accessibility",
                        symbol: "hand.raised.fill",
                        tone: .permission,
                        action: .turnOn(.accessibility)
                    )
                }
                .buttonStyle(.toolboxSecondary)
                .help("The card modules show when Accessibility is off")
                .pointerCursor()
            }

            Divider()

            SettingRow("Long text", subtitle: "Wrapping in a card.") {
                Button("Show card") {
                    state.cancel()
                    toast.show(
                        title: "Capture looks black. Check Screen Recording.",
                        subtitle: "macOS hides other apps' windows until Toolbox is allowed to record the screen.",
                        symbol: "record.circle.badge.exclamationmark",
                        tone: .permission,
                        action: HUDToastAction(title: "Turn on") {
                            HUDToast.shared.show(title: "Button pressed", tone: .success)
                        }
                    )
                }
                .buttonStyle(.toolboxSecondary)
                .help("Two-line title and a long subtitle")
                .pointerCursor()
            }
        }
    }

    // MARK: Sequences

    private var sequencesSection: some View {
        FeatureSection("Sequences", subtitle: "Morphing between toasts.") {
            sequenceRow(
                "Loading to done",
                subtitle: "A spinner that resolves.",
                name: "loading"
            ) {
                state.run("loading", [
                    (0, { HUDToast.shared.showLoading(title: "Applying Work", subtitle: "2 displays", tone: .accent(.indigo)) }),
                    (1.6, { HUDToast.shared.show(title: "Applied Work", subtitle: "3 windows placed", tone: .accent(.indigo)) })
                ])
            }

            Divider()

            sequenceRow("Pill to card", subtitle: "Shape morph and click handling.", name: "morph") {
                state.run("morph", [
                    (0, { HUDToast.shared.show(title: "Copied to clipboard", symbol: "doc.on.clipboard") }),
                    (1.0, {
                        HUDToast.shared.show(
                            title: "Copied",
                            subtitle: "Auto-paste needs Accessibility.",
                            symbol: "doc.on.clipboard",
                            tone: .permission,
                            action: HUDToastAction(title: "Turn on") {
                                HUDToast.shared.show(title: "Button pressed", tone: .success)
                            }
                        )
                    })
                ])
            }

            Divider()

            sequenceRow("Rapid replacement", subtitle: "Four toasts in quick succession.", name: "rapid") {
                state.run("rapid", [
                    (0, { HUDToast.shared.show(title: "Hi") }),
                    (0.6, { HUDToast.shared.show(title: "Shortcut already in use", tone: .warning) }),
                    (0.6, {
                        HUDToast.shared.show(
                            title: "Focus Zoom or switch scope to Everywhere to toggle camera",
                            symbol: "video.slash",
                            tone: .info
                        )
                    }),
                    (0.8, { HUDToast.shared.show(title: "All toast sizes verified", symbol: "checkmark.seal.fill") })
                ])
            }

            Divider()

            sequenceRow("Every tone", subtitle: "One of each, in order.", name: "tones") {
                state.run("tones", ToastPreviewPreset.allCases.enumerated().map { index, preset in
                    (index == 0 ? 0 : 0.9, {
                        HUDToast.shared.show(
                            title: preset.defaultMessage,
                            symbol: preset.symbol,
                            tone: preset.tone,
                            duration: 1.2
                        )
                    })
                })
            }
        }
    }

    private func sequenceRow(
        _ title: String,
        subtitle: String,
        name: String,
        start: @escaping () -> Void
    ) -> some View {
        let isRunning = state.runningSequence == name
        return SettingRow(title, subtitle: subtitle) {
            Button(isRunning ? "Stop" : "Run") {
                if isRunning {
                    state.cancel()
                    toast.dismiss()
                } else {
                    start()
                }
            }
            .buttonStyle(.toolboxSecondary(tint: .purple))
            .help(isRunning ? "Stop and hide the toast" : "Play \(title.lowercased())")
            .pointerCursor()
        }
    }

    // MARK: Edge cases

    private var edgeCasesSection: some View {
        FeatureSection("Edge cases", subtitle: "Text lengths and screen-edge clamping.") {
            SettingRow("Text length", subtitle: "Overflow clamps to the screen.") {
                HStack(spacing: 6) {
                    ForEach(ToastTestScenario.allCases) { scenario in
                        Button(scenario.label) {
                            state.cancel()
                            toast.show(
                                title: scenario.title,
                                symbol: scenario.symbol,
                                tone: scenario.preset.tone,
                                duration: state.timing.duration
                            )
                        }
                        .buttonStyle(.toolboxSecondary)
                        .help(scenario.title)
                        .pointerCursor()
                    }
                }
                .fixedSize(horizontal: true, vertical: false)
            }
        }
    }
}
