import AppKit
import Carbon
import SwiftUI

enum ShortcutsHubFilter: String, CaseIterable, Identifiable {
    case all = "All"
    case active = "Active"
    case changed = "Changed"
    case unassigned = "Unassigned"
    case conflicts = "Conflicts"

    var id: String { rawValue }
}

enum KeyMapModifierFamily: String, CaseIterable, Identifiable {
    case toolboxChord = "⌃ ⌥ ⌘"
    case optionCommand = "⌥ ⌘"
    case shiftCommand = "⇧ ⌘"
    case classicHyper = "⌃ ⌥ ⇧ ⌘"

    var id: String { rawValue }

    var modifiers: [KeyModifier] {
        switch self {
        case .toolboxChord: return [.control, .option, .command]
        case .optionCommand: return [.option, .command]
        case .shiftCommand: return [.shift, .command]
        case .classicHyper: return [.control, .option, .shift, .command]
        }
    }
}

/// A reset to defaults that is waiting for the user to confirm it.
struct ShortcutsHubResetRequest: Equatable {
    enum Scope: Equatable {
        case all
        case feature(moduleID: String, name: String)
    }

    let scope: Scope
    /// How many built-in shortcuts will go back to their defaults.
    let count: Int
    /// Whether shortcuts on the user's own commands, profiles, or zones are in scope (and kept).
    let keepsOwnShortcuts: Bool

    /// Returns nil when nothing in scope differs from its default.
    static func make(scope: Scope, config: ToolboxConfig) -> ShortcutsHubResetRequest? {
        let moduleID = scope.moduleID
        let count = ShortcutCatalog.changedDescriptors(inModule: moduleID, in: config).count
        guard count > 0 else { return nil }
        let keepsOwn = ShortcutCatalog.descriptors(in: config).contains { descriptor in
            (moduleID == nil || descriptor.moduleID == moduleID)
                && descriptor.isUserCreated
                && !descriptor.read(config).isEmpty
        }
        return ShortcutsHubResetRequest(scope: scope, count: count, keepsOwnShortcuts: keepsOwn)
    }

    var moduleID: String? { scope.moduleID }

    var title: String {
        switch scope {
        case .all:
            return count == 1 ? "Reset 1 Shortcut?" : "Reset \(count) Shortcuts?"
        case .feature(_, let name):
            return "Reset \(name) Shortcuts?"
        }
    }

    var message: String {
        let reset = count == 1
            ? "1 shortcut goes back to its default."
            : "\(count) shortcuts go back to their defaults."
        guard keepsOwnShortcuts else { return reset }
        return reset + " Shortcuts on your own commands, profiles, and zones stay."
    }

    var doneToast: String {
        switch scope {
        case .all: return "Shortcuts reset to defaults"
        case .feature(_, let name): return "\(name) shortcuts reset"
        }
    }
}

extension ShortcutsHubResetRequest.Scope {
    var moduleID: String? {
        if case .feature(let moduleID, _) = self { return moduleID }
        return nil
    }
}

/// Which feature cards start collapsed on the Shortcuts page.
enum ShortcutsHubCollapse {
    static let defaultsKey = "ShortcutsHub.collapsedFeatures"

    /// The user's own choice wins. Otherwise a feature starts collapsed when it is off.
    static func isCollapsed(moduleID: String, isFeatureOn: Bool, choices: [String: Bool]) -> Bool {
        choices[moduleID] ?? !isFeatureOn
    }

    /// Self-tests and snapshots never read or write the user's saved choices.
    static func defaultStore() -> UserDefaults? {
        let args = ProcessInfo.processInfo.arguments
        if args.contains("--self-test") || args.contains("--snapshot-ui") {
            return nil
        }
        return .standard
    }
}

@MainActor
final class ShortcutsHubUIState: ObservableObject {
    @Published var searchQuery: String = ""
    @Published var filter: ShortcutsHubFilter = .all
    @Published var hideDisabledFeatures: Bool = false
    @Published var isKeyMapExpanded: Bool = false
    @Published var selectedKeyMapFamily: KeyMapModifierFamily = .toolboxChord
    /// Expand/collapse choices the user made, keyed by module ID (true = collapsed). Remembered across visits.
    @Published private(set) var collapseChoices: [String: Bool] = [:]
    @Published var expandedSecondaryModules: Set<String> = []
    @Published var highlightedDescriptorID: String? = nil
    @Published var isPressKeyToFindActive: Bool = false
    @Published var lastFoundShortcut: ShortcutSpec? = nil
    @Published var pendingReset: ShortcutsHubResetRequest? = nil

    private let store: UserDefaults?
    private var keyFindMonitor: Any?
    private var highlightClearTask: Task<Void, Never>?

    init(store: UserDefaults? = ShortcutsHubCollapse.defaultStore()) {
        self.store = store
        collapseChoices = (store?.dictionary(forKey: ShortcutsHubCollapse.defaultsKey) as? [String: Bool]) ?? [:]
    }

    /// Filters and searches show every matching row, so cards can't be collapsed while one is active.
    var isShowingAllRows: Bool {
        filter != .all || !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func isCollapsed(moduleID: String, isFeatureOn: Bool) -> Bool {
        guard !isShowingAllRows else { return false }
        return ShortcutsHubCollapse.isCollapsed(
            moduleID: moduleID,
            isFeatureOn: isFeatureOn,
            choices: collapseChoices
        )
    }

    func setCollapsed(_ collapsed: Bool, moduleIDs: some Sequence<String>) {
        var next = collapseChoices
        for moduleID in moduleIDs {
            next[moduleID] = collapsed
        }
        guard next != collapseChoices else { return }
        collapseChoices = next
        store?.set(next, forKey: ShortcutsHubCollapse.defaultsKey)
    }

    func togglePressKeyToFind(onCaptured: @escaping (ShortcutSpec) -> Void) {
        if isPressKeyToFindActive {
            stopPressKeyToFind()
        } else {
            startPressKeyToFind(onCaptured: onCaptured)
        }
    }

    func startPressKeyToFind(onCaptured: @escaping (ShortcutSpec) -> Void) {
        stopPressKeyToFind()
        isPressKeyToFindActive = true
        HotKeyManager.shared.setSuspendedForRecording(true)

        keyFindMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            guard let self, self.isPressKeyToFindActive else { return event }
            let mods = ShortcutRecorderCoordinator.mergedModifiers(eventFlags: event.modifierFlags)

            if event.keyCode == UInt16(kVK_Escape) && mods.isEmpty {
                self.stopPressKeyToFind()
                return nil
            }

            guard let keyName = ShortcutSpec.keyName(for: event.keyCode) else {
                NSSound.beep()
                return nil
            }

            let captured = ShortcutSpec(key: keyName, modifiers: mods)
            guard !mods.isEmpty || captured.isFunctionKey else {
                NSSound.beep()
                return nil
            }

            self.stopPressKeyToFind()
            onCaptured(captured)
            return nil
        }
    }

    func stopPressKeyToFind() {
        if let keyFindMonitor {
            NSEvent.removeMonitor(keyFindMonitor)
            self.keyFindMonitor = nil
        }
        if isPressKeyToFindActive {
            isPressKeyToFindActive = false
            HotKeyManager.shared.setSuspendedForRecording(false)
        }
    }

    func flashHighlight(for descriptorID: String) {
        highlightClearTask?.cancel()
        highlightedDescriptorID = descriptorID
        highlightClearTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(1.4))
            guard !Task.isCancelled else { return }
            if self?.highlightedDescriptorID == descriptorID {
                self?.highlightedDescriptorID = nil
            }
        }
    }
}
