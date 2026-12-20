import SwiftUI

/// What happens when someone picks a combo that is already taken. One rule for every way of
/// setting a shortcut (recording, Pick grid keys, chord cards and switch, Reset):
/// - A combo a Toolbox feature intercepts in its own event tap (Window Switcher's trigger) is refused.
/// - A combo another Toolbox shortcut, a Toolbox menu item, or macOS uses needs a second press
///   (or click) of the same combo. For another Toolbox shortcut, the second press moves it here.
enum ShortcutCaptureVerdict: Equatable {
    case accept
    case blocked(message: String)
    case confirm(owner: String, movesBinding: Bool)

    enum Input {
        case keyPress
        case click
    }

    /// What to show the user, or nil when the combo is accepted.
    func prompt(for input: Input) -> String? {
        switch self {
        case .accept:
            return nil
        case .blocked(let message):
            return message
        case .confirm(let owner, let movesBinding):
            let verb = input == .keyPress ? "Press" : "Click"
            return "Used by \(owner). \(verb) again to \(movesBinding ? "move it here" : "use it anyway")"
        }
    }

    var needsConfirmation: Bool {
        if case .confirm = self { return true }
        return false
    }
}

@MainActor
enum ShortcutConflictGate {
    /// Moving a combo clears the other shortcut at once, so only a binding that saves the moment
    /// it changes may take it: not a new item with no `sourceID` yet, and not a draft that Cancel
    /// can discard (the clear could not be undone). Assign Here follows the same rule.
    static func canMoveBinding(sourceID: String?, editsDraft: Bool) -> Bool {
        sourceID != nil && !editsDraft
    }

    static func verdict(
        for shortcut: ShortcutSpec,
        sourceID: String?,
        editsDraft: Bool = false,
        config: ToolboxConfig,
        hotKeyManager: HotKeyManager
    ) -> ShortcutCaptureVerdict {
        guard !shortcut.isEmpty else { return .accept }
        // The feature would still swallow the combo in its event tap, so moving it can't help.
        if let message = ShortcutCatalog.reservedFeatureConflictDescription(for: shortcut, in: config) {
            return .blocked(message: message)
        }
        let owners = ShortcutCatalog.inAppConflictOwners(for: shortcut, excludingSourceID: sourceID, in: config)
        if !owners.isEmpty {
            return .confirm(
                owner: owners.joined(separator: ", "),
                movesBinding: canMoveBinding(sourceID: sourceID, editsDraft: editsDraft)
            )
        }
        if let owner = hotKeyManager.systemOrMenuConflictOwner(for: shortcut) {
            return .confirm(owner: owner, movesBinding: false)
        }
        return .accept
    }

    /// After a confirmed second press: takes `shortcut` off the other Toolbox shortcuts so it moves
    /// to `sourceID`. Returns false (and leaves `config` alone) when there is nothing to move.
    @discardableResult
    static func clearMovedBindings(
        for shortcut: ShortcutSpec,
        sourceID: String?,
        editsDraft: Bool = false,
        in config: inout ToolboxConfig
    ) -> Bool {
        guard canMoveBinding(sourceID: sourceID, editsDraft: editsDraft),
              let sourceID,
              !shortcut.isEmpty,
              !ShortcutCatalog.inAppConflictOwners(for: shortcut, excludingSourceID: sourceID, in: config).isEmpty else {
            return false
        }
        ShortcutCatalog.clearConflictingShortcuts(matching: shortcut, excludingSourceID: sourceID, in: &config)
        return true
    }

    static func clearMovedBindings(
        for shortcut: ShortcutSpec,
        sourceID: String?,
        editsDraft: Bool = false,
        configManager: ConfigManager
    ) {
        var updated = configManager.config
        guard clearMovedBindings(for: shortcut, sourceID: sourceID, editsDraft: editsDraft, in: &updated) else {
            return
        }
        configManager.config = updated
    }
}

/// The click twin of the recorder's second press, for Pick grid keys, chord cards, the chord
/// switch, and Reset: the first click on a taken combo explains, a second click on it saves.
@MainActor
final class ShortcutClickConfirmation: ObservableObject {
    @Published private(set) var pending: ShortcutSpec?
    @Published private(set) var message: String?
    /// Bumped on every click that didn't save, so views can shake.
    @Published private(set) var refusalCount = 0

    /// Returns true when `candidate` should be saved now.
    func attempt(_ candidate: ShortcutSpec, verdict: ShortcutCaptureVerdict) -> Bool {
        if verdict == .accept || (verdict.needsConfirmation && pending == candidate) {
            reset()
            return true
        }
        pending = verdict.needsConfirmation ? candidate : nil
        message = verdict.prompt(for: .click)
        refusalCount += 1
        return false
    }

    /// Checks `candidate` for `sourceID`; when it should be saved now, a confirmed move has already
    /// taken it off the other Toolbox shortcut.
    func confirmPick(
        _ candidate: ShortcutSpec,
        sourceID: String?,
        editsDraft: Bool = false,
        configManager: ConfigManager = .shared,
        hotKeyManager: HotKeyManager = .shared
    ) -> Bool {
        let verdict = ShortcutConflictGate.verdict(
            for: candidate,
            sourceID: sourceID,
            editsDraft: editsDraft,
            config: configManager.config,
            hotKeyManager: hotKeyManager
        )
        guard attempt(candidate, verdict: verdict) else { return false }
        ShortcutConflictGate.clearMovedBindings(
            for: candidate,
            sourceID: sourceID,
            editsDraft: editsDraft,
            configManager: configManager
        )
        return true
    }

    func reset() {
        if pending != nil { pending = nil }
        if message != nil { message = nil }
    }
}

/// Orange inline notice in the same style as `ShortcutConflictStatusView`, for pick prompts.
struct ShortcutConflictNotice: View {
    let message: String

    var body: some View {
        Label(message, systemImage: "exclamationmark.triangle.fill")
            .toolboxFont(.caption)
            .foregroundStyle(ToolboxTheme.readableAccentText(for: .toolboxWarning))
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(Color.toolboxWarning.opacity(0.10), in: RoundedRectangle(cornerRadius: 7))
            .overlay(
                RoundedRectangle(cornerRadius: 7)
                    .strokeBorder(Color.toolboxWarning.opacity(0.26), lineWidth: 0.75)
            )
    }
}
