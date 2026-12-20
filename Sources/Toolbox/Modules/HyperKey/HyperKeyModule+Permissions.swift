/// Caps Lock Hyper Key needs Accessibility and Input Monitoring while it is on.
extension HyperKeyModule {
    func permissionNeeds(in config: ToolboxConfig) -> [ModulePermissionNeed] {
        guard config.hyperKey.enabled else { return [] }
        return [
            .required(.accessibility, reason: "Lets Caps Lock send ⌃ ⌥ ⌘ to other apps."),
            .required(.inputMonitoring, reason: "macOS also needs it to read Caps Lock on this Mac.")
        ]
    }
}
