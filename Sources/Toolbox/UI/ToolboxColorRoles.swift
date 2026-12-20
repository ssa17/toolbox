import SwiftUI

/// What a colour means in Toolbox. Use these for status and notices; each module keeps its
/// own identity colour (`accentColor`) for its pages and icons.
///
/// - permission: orange, and only for macOS permissions (see `feature-pages-upgrade-plan.md` §2)
/// - warning: yellow, for problems that aren't permissions (failed actions, conflicts, paused)
/// - danger: red, for destructive actions and hard errors
/// - success: green
/// - developer: purple, for Developer Tools and simulations
/// - info: blue
extension Color {
    static let toolboxPermission = Color.orange
    static let toolboxWarning = Color.yellow
    static let toolboxDanger = Color.red
    static let toolboxSuccess = Color.green
    static let toolboxDeveloper = Color.purple
    static let toolboxInfo = Color.blue
}

extension ToolboxModule {
    /// The status colour for a module that needs attention: permission orange when a
    /// permission is missing, warning yellow when Toolbox is paused, nil when it's fine.
    func attentionTint(in config: ToolboxConfig) -> Color? {
        guard needsAttention(in: config) else { return nil }
        return isMissingRequiredPermission(in: config) ? .toolboxPermission : .toolboxWarning
    }
}

/// Lets `.foregroundStyle(.toolboxWarning)` and friends resolve like SwiftUI's `.red`.
extension ShapeStyle where Self == Color {
    static var toolboxPermission: Color { Color.toolboxPermission }
    static var toolboxWarning: Color { Color.toolboxWarning }
    static var toolboxDanger: Color { Color.toolboxDanger }
    static var toolboxSuccess: Color { Color.toolboxSuccess }
    static var toolboxDeveloper: Color { Color.toolboxDeveloper }
    static var toolboxInfo: Color { Color.toolboxInfo }
}
