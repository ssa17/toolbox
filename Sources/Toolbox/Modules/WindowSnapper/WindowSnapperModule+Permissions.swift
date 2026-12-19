/// Window Snapper's permissions: Accessibility (required, the default) plus optional Screen
/// Recording for live window previews on the Top Edge Panel's app cards. Without it the
/// cards show app icons.
extension WindowSnapperModule {
    func permissionNeeds(in config: ToolboxConfig) -> [ModulePermissionNeed] {
        var needs = defaultPermissionNeeds
        let panel = config.windowSnapper.topEdgePanel
        if panel.enabled && panel.showAppCards && panel.showWindowThumbnails {
            needs.append(.optional(.screenRecording, reason: "Window previews need Screen Recording."))
        }
        return needs
    }
}
