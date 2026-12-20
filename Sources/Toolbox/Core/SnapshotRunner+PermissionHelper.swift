import AppKit
import SwiftUI

@MainActor
extension SnapshotRunner {
    /// Permission drag card: pending (Accessibility, Input Monitoring) and granted.
    static func snapshotPermissionHelper(outURL: URL) {
        let states: [(file: String, kind: ModulePermissionNeed.Kind, phase: PermissionHelperPhase)] = [
            ("permission_helper_accessibility", .accessibility, .showing),
            ("permission_helper_input_monitoring", .inputMonitoring, .showing),
            ("permission_helper_granted", .accessibility, .granted)
        ]
        let size = PermissionHelperPanelController.measuredCardSize(model: PermissionHelperModel(kind: .accessibility))
        for state in states {
            let model = PermissionHelperModel(kind: state.kind, phase: state.phase)
            saveViewSnapshot(
                PermissionHelperView(model: model)
                    .frame(width: size.width, height: size.height)
                    .padding(20),
                size: NSSize(width: size.width + 40, height: size.height + 40),
                to: outURL.appendingPathComponent("\(state.file).png")
            )
        }
    }
}
