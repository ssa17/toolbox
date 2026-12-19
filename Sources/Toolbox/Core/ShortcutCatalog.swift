import Foundation

/// Declarative metadata and read/write accessors for a single configurable shortcut in Toolbox.
struct ShortcutDescriptor: Identifiable {
    let id: String
    let moduleID: String
    let moduleName: String
    let actionTitle: String
    let subtitle: String
    let registrationKey: String?
    let isPrimary: Bool
    let defaultSpec: ShortcutSpec
    /// Shortcuts on things the user made (custom commands, snap profiles, custom zones) have no
    /// built-in default, so resetting to defaults leaves them alone.
    var isUserCreated: Bool = false
    let conflictDisplayLabel: String
    let isModuleEnabled: (ToolboxConfig) -> Bool
    let participatesInConflicts: (ToolboxConfig, String?) -> Bool
    let read: (ToolboxConfig) -> ShortcutSpec
    let write: (ShortcutSpec, inout ToolboxConfig) -> Void
}

/// Single declarative source of truth for all configurable shortcuts across Toolbox modules.
enum ShortcutCatalog {
    static let primaryWindowSnapperActions: Set<WindowSnapperHotKeyAction> = [
        .leftHalf,
        .rightHalf,
        .topHalf,
        .bottomHalf,
        .maximize
    ]

    static func descriptors(in config: ToolboxConfig) -> [ShortcutDescriptor] {
        var result: [ShortcutDescriptor] = []

        result.append(ShortcutDescriptor(
            id: "dock_minimize",
            moduleID: "dock_minimize",
            moduleName: "Dock Click to Minimize",
            actionTitle: "Toggle Dock Minimize",
            subtitle: "Enable or disable Dock Click to Minimize globally.",
            registrationKey: "dock_minimize.toggle",
            isPrimary: true,
            defaultSpec: .none,
            conflictDisplayLabel: "Dock Click to Minimize",
            isModuleEnabled: { $0.dockMinimize.enabled },
            participatesInConflicts: { _, _ in true },
            read: { $0.dockMinimize.shortcut },
            write: { spec, cfg in cfg.dockMinimize.shortcut = spec }
        ))

        result.append(ShortcutDescriptor(
            id: "clipboard",
            moduleID: "clipboard",
            moduleName: "Clipboard History",
            actionTitle: "Open Clipboard History",
            subtitle: "Show the searchable floating clipboard history popover.",
            registrationKey: "clipboard.toggle",
            isPrimary: true,
            defaultSpec: ClipboardConfig().shortcut,
            conflictDisplayLabel: "Clipboard History",
            isModuleEnabled: { $0.clipboard.enabled },
            participatesInConflicts: { cfg, _ in cfg.clipboard.enabled },
            read: { $0.clipboard.shortcut },
            write: { spec, cfg in cfg.clipboard.shortcut = spec }
        ))

        result.append(ShortcutDescriptor(
            id: "port_killer",
            moduleID: "port_killer",
            moduleName: "Port Killer",
            actionTitle: "Toggle Port Killer",
            subtitle: "Inspect listening TCP ports and terminate stuck dev servers.",
            registrationKey: "port_killer.toggle",
            isPrimary: true,
            defaultSpec: PortKillerConfig().shortcut,
            conflictDisplayLabel: "Port Killer",
            isModuleEnabled: { $0.portKiller.enabled },
            participatesInConflicts: { cfg, _ in cfg.portKiller.enabled },
            read: { $0.portKiller.shortcut },
            write: { spec, cfg in cfg.portKiller.shortcut = spec }
        ))

        result.append(ShortcutDescriptor(
            id: "screen_ocr",
            moduleID: "screen_ocr",
            moduleName: "Screen OCR",
            actionTitle: "Capture Screen Text / QR",
            subtitle: "Drag-select any screen region to copy text or QR payloads.",
            registrationKey: "screen_ocr.capture",
            isPrimary: true,
            defaultSpec: ScreenOCRConfig().shortcut,
            conflictDisplayLabel: "Screen OCR",
            isModuleEnabled: { $0.screenOCR.enabled },
            participatesInConflicts: { cfg, _ in cfg.screenOCR.enabled },
            read: { $0.screenOCR.shortcut },
            write: { spec, cfg in cfg.screenOCR.shortcut = spec }
        ))

        result.append(ShortcutDescriptor(
            id: "quick_screenshot",
            moduleID: "quick_screenshot",
            moduleName: "Quick Screenshot",
            actionTitle: "Capture Quick Screenshot",
            subtitle: "Capture an area or window to annotate, redact secrets, copy, or save.",
            registrationKey: "quick_screenshot.capture",
            isPrimary: true,
            defaultSpec: QuickScreenshotConfig().shortcut,
            conflictDisplayLabel: "Quick Screenshot",
            isModuleEnabled: { $0.quickScreenshot.enabled },
            participatesInConflicts: { cfg, _ in cfg.quickScreenshot.enabled },
            read: { $0.quickScreenshot.shortcut },
            write: { spec, cfg in cfg.quickScreenshot.shortcut = spec }
        ))

        result.append(ShortcutDescriptor(
            id: "image_compressor",
            moduleID: "image_compressor",
            moduleName: "Image Studio",
            actionTitle: "Open Image Studio",
            subtitle: "Compress, resize, convert, strip EXIF/GPS metadata, and crop images offline.",
            registrationKey: "image_compressor.toggle",
            isPrimary: true,
            defaultSpec: ImageCompressorConfig().shortcut,
            conflictDisplayLabel: "Image Studio",
            isModuleEnabled: { $0.imageCompressor.enabled },
            participatesInConflicts: { cfg, _ in cfg.imageCompressor.enabled },
            read: { $0.imageCompressor.shortcut },
            write: { spec, cfg in cfg.imageCompressor.shortcut = spec }
        ))

        result.append(ShortcutDescriptor(
            id: "keep_awake",
            moduleID: "keep_awake",
            moduleName: "Keep Awake",
            actionTitle: "Toggle Temp Timer",
            subtitle: "Start or stop a temporary awake session.",
            registrationKey: "keep_awake.toggle",
            isPrimary: true,
            defaultSpec: KeepAwakeConfig().shortcut,
            conflictDisplayLabel: "Temp Timer",
            // Persistent module: the shortcut toggles the temp timer; persistent
            // mode is armed via the persistent toggle (header, dashboard, menu bar).
            isModuleEnabled: { _ in true },
            participatesInConflicts: { _, _ in true },
            read: { $0.keepAwake.shortcut },
            write: { spec, cfg in cfg.keepAwake.shortcut = spec }
        ))

        let defaultCommandsByID = Dictionary(uniqueKeysWithValues: CustomCommand.defaults.map { ($0.id, $0.shortcut) })
        for cmd in config.customCommands.commands {
            let cmdID = cmd.id
            let cmdName = cmd.name
            result.append(ShortcutDescriptor(
                id: "custom_command.\(cmdID)",
                moduleID: "custom_commands",
                moduleName: "Custom Commands",
                actionTitle: cmdName,
                subtitle: cmd.kind.label,
                registrationKey: "custom_command.\(cmdID)",
                isPrimary: true,
                defaultSpec: defaultCommandsByID[cmdID] ?? .none,
                isUserCreated: defaultCommandsByID[cmdID] == nil,
                conflictDisplayLabel: "Custom Command '\(cmdName)'",
                isModuleEnabled: { $0.customCommands.enabled && ($0.customCommands.commands.first(where: { $0.id == cmdID })?.enabled ?? false) },
                participatesInConflicts: { cfg, _ in
                    cfg.customCommands.enabled && (cfg.customCommands.commands.first(where: { $0.id == cmdID })?.enabled ?? false)
                },
                read: { cfg in
                    cfg.customCommands.commands.first(where: { $0.id == cmdID })?.shortcut ?? .none
                },
                write: { spec, cfg in
                    if let idx = cfg.customCommands.commands.firstIndex(where: { $0.id == cmdID }) {
                        cfg.customCommands.commands[idx].shortcut = spec
                    }
                }
            ))
        }

        result.append(ShortcutDescriptor(
            id: "scroll_direction",
            moduleID: "scroll_direction",
            moduleName: "Scroll Direction",
            actionTitle: "Toggle Scroll Inversion",
            subtitle: "Enable or disable scroll wheel inversion globally.",
            registrationKey: "scroll_direction.toggle",
            isPrimary: true,
            defaultSpec: .none,
            conflictDisplayLabel: "Scroll Direction",
            isModuleEnabled: { $0.scrollDirection.enabled },
            participatesInConflicts: { _, _ in true },
            read: { $0.scrollDirection.shortcut },
            write: { spec, cfg in cfg.scrollDirection.shortcut = spec }
        ))

        let callParticipates: (ToolboxConfig, String?) -> Bool = { cfg, excludingSourceID in
            cfg.callControls.enabled || (excludingSourceID?.hasPrefix("call_controls.") == true)
        }
        result.append(ShortcutDescriptor(
            id: "call_controls.mic",
            moduleID: "call_controls",
            moduleName: "Call Controls",
            actionTitle: "Toggle Mic Mute",
            subtitle: "Unified mic mute across macOS and active call apps.",
            registrationKey: nil,
            isPrimary: true,
            defaultSpec: CallControlsConfig.defaultMicShortcut,
            conflictDisplayLabel: "Call Controls (Mic Keybind)",
            isModuleEnabled: { $0.callControls.enabled },
            participatesInConflicts: callParticipates,
            read: { $0.callControls.micShortcut },
            write: { spec, cfg in cfg.callControls.micShortcut = spec }
        ))
        result.append(ShortcutDescriptor(
            id: "call_controls.video",
            moduleID: "call_controls",
            moduleName: "Call Controls",
            actionTitle: "Toggle Camera Video",
            subtitle: "Toggle video in your active or background call app.",
            registrationKey: nil,
            isPrimary: true,
            defaultSpec: CallControlsConfig.defaultVideoShortcut,
            conflictDisplayLabel: "Call Controls (Video Keybind)",
            isModuleEnabled: { $0.callControls.enabled },
            participatesInConflicts: callParticipates,
            read: { $0.callControls.videoShortcut },
            write: { spec, cfg in cfg.callControls.videoShortcut = spec }
        ))
        result.append(ShortcutDescriptor(
            id: "call_controls.os_mute",
            moduleID: "call_controls",
            moduleName: "Call Controls",
            actionTitle: "OS Hardware Mic Mute",
            subtitle: "Directly mute or unmute the default macOS input device.",
            registrationKey: "call_controls.os_mute",
            isPrimary: false,
            defaultSpec: .none,
            conflictDisplayLabel: "Call Controls (OS Mic Mute)",
            isModuleEnabled: { $0.callControls.enabled },
            participatesInConflicts: callParticipates,
            read: { $0.callControls.osMuteShortcut },
            write: { spec, cfg in cfg.callControls.osMuteShortcut = spec }
        ))
        result.append(ShortcutDescriptor(
            id: "call_controls.cycle_output",
            moduleID: "call_controls",
            moduleName: "Call Controls",
            actionTitle: "Cycle Audio Output",
            subtitle: "Switch between your favorite audio output devices.",
            registrationKey: "call_controls.cycle_output",
            isPrimary: false,
            defaultSpec: .none,
            conflictDisplayLabel: "Call Controls (Cycle Output)",
            isModuleEnabled: { $0.callControls.enabled },
            participatesInConflicts: callParticipates,
            read: { $0.callControls.cycleOutputShortcut },
            write: { spec, cfg in cfg.callControls.cycleOutputShortcut = spec }
        ))

        let snapHotKeyParticipates: (ToolboxConfig, String?) -> Bool = { cfg, excludingSourceID in
            (cfg.windowSnapper.enabled && cfg.windowSnapper.keyboardSnappingEnabled)
                || (excludingSourceID?.hasPrefix("window_snapper.") == true)
        }
        let snapHotKeyDefaults = WindowSnapperHotKeys.toolboxSafe
        for action in WindowSnapperHotKeyAction.allCases {
            result.append(ShortcutDescriptor(
                id: action.sourceID,
                moduleID: "window_snapper",
                moduleName: "Window Snapper",
                actionTitle: action.label,
                subtitle: windowSnapperSubtitle(for: action),
                registrationKey: action.registrationName,
                isPrimary: primaryWindowSnapperActions.contains(action),
                defaultSpec: snapHotKeyDefaults.shortcut(for: action),
                conflictDisplayLabel: "Window Snapper (\(action.label))",
                isModuleEnabled: { $0.windowSnapper.enabled && $0.windowSnapper.keyboardSnappingEnabled },
                participatesInConflicts: snapHotKeyParticipates,
                read: { $0.windowSnapper.hotKeys.shortcut(for: action) },
                write: { spec, cfg in cfg.windowSnapper.hotKeys.setShortcut(spec, for: action) }
            ))
        }

        let snapProfileZoneParticipates: (ToolboxConfig, String?) -> Bool = { cfg, excludingSourceID in
            cfg.windowSnapper.enabled || (excludingSourceID?.hasPrefix("window_snapper.") == true)
        }
        for profile in config.windowSnapper.profiles {
            let profileID = profile.id
            let profileName = profile.name
            result.append(ShortcutDescriptor(
                id: "window_snapper.profile.\(profileID)",
                moduleID: "window_snapper",
                moduleName: "Window Snapper",
                actionTitle: "Profile: \(profileName)",
                subtitle: "Apply or restore workspace profile '\(profileName)'.",
                registrationKey: "window_snapper.profile.\(profileID)",
                isPrimary: false,
                defaultSpec: .none,
                isUserCreated: true,
                conflictDisplayLabel: "Window Snapper Profile '\(profileName)'",
                isModuleEnabled: { $0.windowSnapper.enabled },
                participatesInConflicts: snapProfileZoneParticipates,
                read: { cfg in
                    cfg.windowSnapper.profiles.first(where: { $0.id == profileID })?.shortcut ?? .none
                },
                write: { spec, cfg in
                    if let idx = cfg.windowSnapper.profiles.firstIndex(where: { $0.id == profileID }) {
                        cfg.windowSnapper.profiles[idx].shortcut = spec
                    }
                }
            ))
        }

        for layout in config.windowSnapper.displayLayouts {
            let layoutID = layout.id
            for zone in layout.customZones {
                let zoneID = zone.id
                let zoneName = zone.name
                result.append(ShortcutDescriptor(
                    id: "window_snapper.zone.\(layoutID).\(zoneID)",
                    moduleID: "window_snapper",
                    moduleName: "Window Snapper",
                    actionTitle: "Zone: \(zoneName)",
                    subtitle: "Snap focused window to custom zone '\(zoneName)'.",
                    registrationKey: "window_snapper.zone.\(layoutID).\(zoneID)",
                    isPrimary: false,
                    defaultSpec: .none,
                    isUserCreated: true,
                    conflictDisplayLabel: "Window Snapper Zone '\(zoneName)'",
                    isModuleEnabled: { $0.windowSnapper.enabled },
                    participatesInConflicts: snapProfileZoneParticipates,
                    read: { cfg in
                        cfg.windowSnapper.displayLayouts
                            .first(where: { $0.id == layoutID })?
                            .customZones
                            .first(where: { $0.id == zoneID })?
                            .shortcut ?? .none
                    },
                    write: { spec, cfg in
                        guard let lIdx = cfg.windowSnapper.displayLayouts.firstIndex(where: { $0.id == layoutID }),
                              let zIdx = cfg.windowSnapper.displayLayouts[lIdx].customZones.firstIndex(where: { $0.id == zoneID }) else {
                            return
                        }
                        cfg.windowSnapper.displayLayouts[lIdx].customZones[zIdx].shortcut = spec
                    }
                ))
            }
        }

        result.append(ShortcutDescriptor(
            id: "window_switcher.current_app",
            moduleID: "window_switcher",
            moduleName: "Window Switcher",
            actionTitle: "Switch Current App Windows",
            subtitle: "Open Window Switcher filtered to windows of the frontmost app.",
            registrationKey: "window_switcher.current_app",
            isPrimary: true,
            defaultSpec: .none,
            conflictDisplayLabel: "Window Switcher (Current App Only)",
            isModuleEnabled: { $0.windowSwitcher.enabled },
            participatesInConflicts: { cfg, _ in cfg.windowSwitcher.enabled },
            read: { $0.windowSwitcher.currentAppOnlyShortcut },
            write: { spec, cfg in cfg.windowSwitcher.currentAppOnlyShortcut = spec }
        ))

        return result
    }

    static var allStaticDefaults: [ShortcutDescriptor] {
        descriptors(in: ToolboxConfig())
    }

    static func inAppConflictDescription(
        for shortcut: ShortcutSpec,
        excludingSourceID: String?,
        in config: ToolboxConfig,
        descriptors: [ShortcutDescriptor]? = nil
    ) -> String? {
        let matches = inAppConflictOwners(
            for: shortcut,
            excludingSourceID: excludingSourceID,
            in: config,
            descriptors: descriptors
        )
        guard !matches.isEmpty else { return nil }
        return "Conflicts with \(matches.joined(separator: ", ")) (\(shortcut.displayString))."
    }

    /// Display labels of the other active Toolbox shortcuts bound to `shortcut`.
    static func inAppConflictOwners(
        for shortcut: ShortcutSpec,
        excludingSourceID: String?,
        in config: ToolboxConfig,
        descriptors: [ShortcutDescriptor]? = nil
    ) -> [String] {
        guard !shortcut.isEmpty else { return [] }
        var matches: [String] = []
        for descriptor in descriptors ?? Self.descriptors(in: config) {
            guard descriptor.id != excludingSourceID,
                  descriptor.participatesInConflicts(config, excludingSourceID) else {
                continue
            }
            let current = descriptor.read(config)
            if !current.isEmpty && current == shortcut {
                matches.append(descriptor.conflictDisplayLabel)
            }
        }
        return matches
    }

    /// Names a Toolbox feature that intercepts `shortcut` in its own event tap instead of through a
    /// recordable shortcut (today: the Window Switcher trigger and its Shift-reverse), so recorders can
    /// say who owns it. "Assign Here" can't clear these; the user changes them in that feature.
    static func reservedFeatureConflictDescription(
        for shortcut: ShortcutSpec,
        in config: ToolboxConfig
    ) -> String? {
        guard !shortcut.isEmpty, config.windowSwitcher.enabled else { return nil }
        let trigger = config.windowSwitcher.triggerShortcutSpec
        let reverse = ShortcutSpec(key: trigger.key, modifiers: trigger.modifiers + [.shift])
        if shortcut == trigger {
            return "Used by Window Switcher to open the switcher. Change its trigger in Window Switcher settings."
        }
        if shortcut == reverse {
            return "Used by Window Switcher to cycle backwards. Change its trigger in Window Switcher settings."
        }
        return nil
    }

    static func clearConflictingShortcuts(
        matching shortcut: ShortcutSpec,
        excludingSourceID: String?,
        in config: inout ToolboxConfig
    ) {
        guard !shortcut.isEmpty else { return }
        let snapshot = descriptors(in: config)
        for descriptor in snapshot {
            guard descriptor.id != excludingSourceID,
                  descriptor.participatesInConflicts(config, excludingSourceID) else {
                continue
            }
            if descriptor.read(config) == shortcut {
                descriptor.write(.none, &config)
            }
        }
    }

    @MainActor
    static func activeConflictDescriptorIDs(
        in config: ToolboxConfig,
        hotKeyManager: HotKeyManager
    ) -> Set<String> {
        var conflicts = Set<String>()
        // Build the descriptor list once: the conflict check below used to rebuild the whole
        // array per descriptor, making this O(N^2) on every body evaluation.
        let descriptors = descriptors(in: config)
        for descriptor in descriptors {
            let shortcut = descriptor.read(config)
            guard !shortcut.isEmpty, descriptor.participatesInConflicts(config, nil) else { continue }
            if inAppConflictDescription(
                for: shortcut,
                excludingSourceID: descriptor.id,
                in: config,
                descriptors: descriptors
            ) != nil {
                conflicts.insert(descriptor.id)
                continue
            }
            if reservedFeatureConflictDescription(for: shortcut, in: config) != nil {
                conflicts.insert(descriptor.id)
                continue
            }
            if let regKey = descriptor.registrationKey, hotKeyManager.registrationErrors[regKey] != nil {
                conflicts.insert(descriptor.id)
                continue
            }
            if hotKeyManager.systemOrMenuConflictDescription(for: shortcut) != nil {
                conflicts.insert(descriptor.id)
            }
        }
        return conflicts
    }

    static func activeBindingCount(in config: ToolboxConfig) -> Int {
        descriptors(in: config).reduce(0) { count, descriptor in
            let shortcut = descriptor.read(config)
            return count + (descriptor.isModuleEnabled(config) && !shortcut.isEmpty ? 1 : 0)
        }
    }

    /// True when a built-in shortcut no longer matches its default. User-created ones never count.
    static func isChanged(_ descriptor: ShortcutDescriptor, in config: ToolboxConfig) -> Bool {
        !descriptor.isUserCreated && descriptor.read(config) != descriptor.defaultSpec
    }

    /// Changed shortcuts, optionally limited to one feature.
    static func changedDescriptors(inModule moduleID: String? = nil, in config: ToolboxConfig) -> [ShortcutDescriptor] {
        descriptors(in: config).filter { descriptor in
            (moduleID == nil || descriptor.moduleID == moduleID) && isChanged(descriptor, in: config)
        }
    }

    /// Puts changed built-in shortcuts back to their defaults (all features, or one) and returns how
    /// many it reset. Shortcuts on user-created commands, profiles, and zones are kept.
    @discardableResult
    static func resetShortcutsToDefaults(inModule moduleID: String? = nil, in config: inout ToolboxConfig) -> Int {
        let changed = changedDescriptors(inModule: moduleID, in: config)
        for descriptor in changed {
            descriptor.write(descriptor.defaultSpec, &config)
        }
        return changed.count
    }

    private static func windowSnapperSubtitle(for action: WindowSnapperHotKeyAction) -> String {
        switch action {
        case .leftHalf, .rightHalf, .topHalf, .bottomHalf:
            return "Cycles 1/2, 2/3, 1/3 on repeated presses."
        case .topLeft, .topRight, .bottomLeft, .bottomRight:
            return "Snaps window into display quadrant."
        case .maximize:
            return "Fills the usable display area edge-to-edge."
        case .center:
            return "Centers window using your configured size fraction."
        case .previousDisplay, .nextDisplay:
            return "Moves window to adjacent display preserving zone proportion."
        case .restorePreSnap:
            return "Returns focused window to its pre-snap frame."
        }
    }
}
