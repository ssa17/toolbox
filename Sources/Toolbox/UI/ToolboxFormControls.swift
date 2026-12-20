import SwiftUI

// MARK: - Form controls shared by feature settings pages (feature pages upgrade, S7)

/// Draft text of a `ToolboxNumberField` (`@State` needs SwiftUIMacros, which CommandLineTools lacks).
@MainActor
final class ToolboxNumberFieldDraft: ObservableObject {
    @Published var text: String

    init(text: String) {
        self.text = text
    }
}

/// Whether a `ToolboxChipPicker` shows its Custom chip as selected.
@MainActor
final class ToolboxChipPickerState: ObservableObject {
    @Published var isCustomSelected: Bool

    init(isCustomSelected: Bool) {
        self.isCustomSelected = isCustomSelected
    }
}

/// The standard on/off switch for settings rows and cards. The label is required: it is
/// hidden on screen but read by VoiceOver, so bare `Toggle("", isOn:)` switches can go.
/// The pointer cursor turns off by itself while the switch is disabled.
struct ToolboxSwitch: View {
    let label: String
    @Binding var isOn: Bool
    var accentColor: Color

    @Environment(\.isEnabled) private var isEnabled

    init(_ label: String, isOn: Binding<Bool>, accentColor: Color = ToolboxTheme.accentBlue) {
        self.label = label
        _isOn = isOn
        self.accentColor = accentColor
    }

    var body: some View {
        Toggle(label, isOn: $isOn)
            .labelsHidden()
            .toggleStyle(ToolboxSwitchToggleStyle(onColor: accentColor))
            .accessibilityLabel(Text(label))
            .pointerCursor(isEnabled)
    }
}

/// Whole-number field with an optional stepper and unit. Typing only accepts digits; the
/// value commits on Return or when focus leaves, clamped to `range`. While the field is
/// not focused it follows outside changes to `value` (presets, resets).
struct ToolboxNumberField: View {
    let accessibilityLabel: String
    @Binding var value: Int
    let range: ClosedRange<Int>
    var step: Int
    var unit: String?
    var showsStepper: Bool
    var fieldWidth: CGFloat

    @StateObject private var draft: ToolboxNumberFieldDraft
    @FocusState private var isFocused: Bool

    init(
        _ accessibilityLabel: String,
        value: Binding<Int>,
        in range: ClosedRange<Int>,
        step: Int = 1,
        unit: String? = nil,
        showsStepper: Bool = true,
        fieldWidth: CGFloat = 68
    ) {
        self.accessibilityLabel = accessibilityLabel
        _value = value
        self.range = range
        self.step = step
        self.unit = unit
        self.showsStepper = showsStepper
        self.fieldWidth = fieldWidth
        _draft = StateObject(wrappedValue: ToolboxNumberFieldDraft(text: String(value.wrappedValue)))
    }

    /// Subtitle for a row holding this field, e.g. "100–5000 ms".
    static func rangeSubtitle(_ range: ClosedRange<Int>, unit: String) -> String {
        "\(range.lowerBound)–\(range.upperBound) \(unit)"
    }

    /// Value a typed draft commits to: the parsed number clamped to `range`, or `current`
    /// when the draft isn't a number.
    static func committedValue(for draft: String, current: Int, in range: ClosedRange<Int>) -> Int {
        guard let parsed = Int(draft) else { return current }
        return min(max(parsed, range.lowerBound), range.upperBound)
    }

    /// `draft` with everything but digits removed.
    static func digitsOnly(_ draft: String) -> String {
        draft.filter(\.isNumber)
    }

    var body: some View {
        HStack(spacing: 6) {
            TextField("", text: $draft.text)
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.center)
                .toolboxFont(.body.monospacedDigit())
                .frame(width: fieldWidth)
                .focused($isFocused)
                .accessibilityLabel(Text(accessibilityLabel))
                .onChange(of: draft.text, initial: false) { _, newValue in
                    let digits = Self.digitsOnly(newValue)
                    if digits != newValue {
                        draft.text = digits
                    }
                }
                .onSubmit {
                    commit()
                }
                .onChange(of: isFocused, initial: false) { _, focused in
                    if !focused {
                        commit()
                    }
                }
                .onChange(of: value, initial: false) { _, newValue in
                    let desired = String(newValue)
                    if draft.text != desired && !isFocused {
                        draft.text = desired
                    }
                }
            if showsStepper {
                Stepper("", value: $value, in: range, step: step)
                    .labelsHidden()
                    .accessibilityLabel(Text(accessibilityLabel))
                    .pointerCursor()
            }
            if let unit {
                Text(unit)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func commit() {
        let committed = Self.committedValue(for: draft.text, current: value, in: range)
        value = committed
        draft.text = String(committed)
    }
}

/// One chip in a `ToolboxChipPicker`.
struct ToolboxChipOption<Value: Hashable>: Identifiable {
    let value: Value
    let label: String
    var help: String?

    var id: Value { value }

    init(_ label: String, value: Value, help: String? = nil) {
        self.label = label
        self.value = value
        self.help = help
    }
}

/// "Custom" chip settings for an `Int` chip picker: picking it reveals a
/// `ToolboxNumberField` under the chips.
struct ToolboxChipCustomField {
    var label: String = "Custom"
    var range: ClosedRange<Int>
    var step: Int = 1
    var unit: String?
    var help: String?

    init(label: String = "Custom", range: ClosedRange<Int>, step: Int = 1, unit: String? = nil, help: String? = nil) {
        self.label = label
        self.range = range
        self.step = step
        self.unit = unit
        self.help = help
    }
}

/// Row of preset chips (`ToolboxPresetChip`). For whole-number settings it can add a
/// "Custom" chip that reveals a number field for values between the presets. A saved value
/// that matches no preset opens with Custom selected.
struct ToolboxChipPicker<Value: Hashable>: View {
    let accessibilityLabel: String
    let options: [ToolboxChipOption<Value>]
    @Binding var selection: Value
    let accentColor: Color
    private let custom: ToolboxChipCustomField?
    private let customField: (() -> ToolboxNumberField)?

    @StateObject private var state: ToolboxChipPickerState

    /// Chips only: one per option.
    init(
        _ accessibilityLabel: String,
        selection: Binding<Value>,
        options: [ToolboxChipOption<Value>],
        accentColor: Color
    ) {
        self.accessibilityLabel = accessibilityLabel
        self.options = options
        _selection = selection
        self.accentColor = accentColor
        self.custom = nil
        self.customField = nil
        _state = StateObject(wrappedValue: ToolboxChipPickerState(isCustomSelected: false))
    }

    /// Whether a saved value should open with the Custom chip selected.
    static func isCustomValue(_ value: Value, options: [ToolboxChipOption<Value>]) -> Bool {
        !options.contains { $0.value == value }
    }

    var body: some View {
        VStack(alignment: .trailing, spacing: 8) {
            HStack(spacing: 6) {
                ForEach(options) { option in
                    ToolboxPresetChip(
                        label: option.label,
                        isSelected: !state.isCustomSelected && selection == option.value,
                        accentColor: accentColor
                    ) {
                        state.isCustomSelected = false
                        selection = option.value
                    }
                    .help(option.help ?? option.label)
                }
                if let custom {
                    ToolboxPresetChip(
                        label: custom.label,
                        isSelected: state.isCustomSelected,
                        accentColor: accentColor
                    ) {
                        state.isCustomSelected = true
                    }
                    .help(custom.help ?? "Enter your own value")
                }
            }
            if state.isCustomSelected, let customField {
                customField()
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(accessibilityLabel))
    }
}

extension ToolboxChipPicker where Value == Int {
    /// Whole-number chips with a "Custom" chip that reveals a number field.
    init(
        _ accessibilityLabel: String,
        value: Binding<Int>,
        options: [ToolboxChipOption<Int>],
        accentColor: Color,
        custom: ToolboxChipCustomField
    ) {
        self.accessibilityLabel = accessibilityLabel
        self.options = options
        _selection = value
        self.accentColor = accentColor
        self.custom = custom
        self.customField = {
            ToolboxNumberField(
                accessibilityLabel,
                value: value,
                in: custom.range,
                step: custom.step,
                unit: custom.unit
            )
        }
        _state = StateObject(wrappedValue: ToolboxChipPickerState(
            isCustomSelected: Self.isCustomValue(value.wrappedValue, options: options)
        ))
    }
}
