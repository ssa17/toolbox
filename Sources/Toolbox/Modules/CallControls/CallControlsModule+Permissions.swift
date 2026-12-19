/// Call Controls' permissions: hardware mute, audio switching, and camera status work
/// without any; Accessibility is optional and only needed for the mic/video shortcuts
/// and mute while typing.
extension CallControlsModule {
    func permissionNeeds(in config: ToolboxConfig) -> [ModulePermissionNeed] {
        guard needsAccessibilityForConfiguredFeatures(config.callControls) else { return [] }
        return [.optional(.accessibility, reason: "Shortcuts and mute while typing need Accessibility.")]
    }
}
