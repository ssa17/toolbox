import SwiftUI

/// Developer preview for Window Snapper's fit dip: when an app won't shrink straight into its
/// zone, the window draws in and grows back out to fill it. This makes every shrinking snap
/// play it, so the motion can be judged on a Mac where no app needs it.
struct DeveloperWindowSnapperPreviewSection: View {
    @ObservedObject private var developerMode = DeveloperModeManager.shared
    @ObservedObject private var configManager = ConfigManager.shared

    private var animationsOff: Bool {
        !configManager.config.windowSnapper.windowAnimationSpeed.isAnimated
    }

    var body: some View {
        FeatureSection(
            "Window Snapper",
            subtitle: "Preview motion that only plays when an app won't fit its zone."
        ) {
            VStack(alignment: .leading, spacing: 12) {
                SettingRow(
                    "Preview fit dip",
                    subtitle: animationsOff
                        ? "Snap animations are off, so the dip is instant."
                        : "Every snap that shrinks a window draws in, then fills the zone."
                ) {
                    Toggle("", isOn: $developerMode.previewSnapFitDip)
                        .labelsHidden()
                        .toggleStyle(ToolboxSwitchToggleStyle(onColor: Color.accentColor))
                        .pointerCursor()
                }
            }
        }
    }
}
