import Foundation

/// The Developer sidebar's collapsible groups, in sidebar order.
enum DeveloperGroup: String, CaseIterable, Hashable, Identifiable, Sendable {
    case updates
    case interface
    case features
    case system
    case diagnostics

    var id: String { rawValue }

    var title: String {
        switch self {
        case .updates: return "Updates"
        case .interface: return "Interface"
        case .features: return "Features"
        case .system: return "System"
        case .diagnostics: return "Diagnostics"
        }
    }

    var symbolName: String {
        switch self {
        case .updates: return "arrow.down.circle"
        case .interface: return "macwindow.on.rectangle"
        case .features: return "square.stack.3d.up"
        case .system: return "cpu"
        case .diagnostics: return "stethoscope"
        }
    }

    var sections: [DeveloperSection] {
        DeveloperSection.allCases.filter { $0.group == self }
    }
}

/// One Developer Tools page. Keep pages small: one job each, a few sections at most.
/// To add a test page: add a case here (in sidebar order), give it a group, title,
/// subtitle and symbol, and route it in `DeveloperToolsView.page`.
enum DeveloperSection: String, CaseIterable, Hashable, Identifiable, Sendable {
    // Updates
    case updateState
    case updateDialog
    case updateSchedule
    // Interface
    case toasts
    case floatingSurfaces
    case permissions
    // Features
    case modules
    case callSimulation
    case callRouting
    case callTelemetry
    case ocrPipeline
    case ocrSelfCheck
    // System
    case eventLog
    case scrollAndPower
    case windowStack
    case hotKeys
    case configCheckpoints
    // Diagnostics
    case healthChecks
    case signing
    case runtime
    case security

    var id: String { rawValue }

    var group: DeveloperGroup {
        switch self {
        case .updateState, .updateDialog, .updateSchedule:
            return .updates
        case .toasts, .floatingSurfaces, .permissions:
            return .interface
        case .modules, .callSimulation, .callRouting, .callTelemetry, .ocrPipeline, .ocrSelfCheck:
            return .features
        case .eventLog, .scrollAndPower, .windowStack, .hotKeys, .configCheckpoints:
            return .system
        case .healthChecks, .signing, .runtime, .security:
            return .diagnostics
        }
    }

    var title: String {
        switch self {
        case .updateState: return "Update state"
        case .updateDialog: return "Update dialog"
        case .updateSchedule: return "Schedule & feed"
        case .toasts: return "Toasts"
        case .floatingSurfaces: return "Floating surfaces"
        case .permissions: return "Permissions"
        case .modules: return "Modules"
        case .callSimulation: return "Call simulation"
        case .callRouting: return "Call routing"
        case .callTelemetry: return "Call telemetry"
        case .ocrPipeline: return "OCR pipeline"
        case .ocrSelfCheck: return "OCR self-check"
        case .eventLog: return "Event log"
        case .scrollAndPower: return "Scroll & power"
        case .windowStack: return "Window stack"
        case .hotKeys: return "Hotkeys"
        case .configCheckpoints: return "Config checkpoints"
        case .healthChecks: return "Health checks"
        case .signing: return "Signing"
        case .runtime: return "Runtime"
        case .security: return "Security"
        }
    }

    var subtitle: String {
        switch self {
        case .updateState: return "Fake update states across the app."
        case .updateDialog: return "Preview every stage of the update window."
        case .updateSchedule: return "Watch background checks and probe the live feed."
        case .toasts: return "Preview tones, action cards, timing and sequences."
        case .floatingSurfaces: return "Open popovers, the call pill and snap motion."
        case .permissions: return "Simulate grants and preview the drag card."
        case .modules: return "Inspect, reload or open each module."
        case .callSimulation: return "Fake call apps and drive the floating pill."
        case .callRouting: return "Dry-run keybind routing and probe app menus."
        case .callTelemetry: return "Live audio, camera and event tap state."
        case .ocrPipeline: return "Run the live capture pipeline stage by stage."
        case .ocrSelfCheck: return "Recognize a built-in sample without permissions."
        case .eventLog: return "Stream module events live."
        case .scrollAndPower: return "Scroll tap stats and Keep Awake internals."
        case .windowStack: return "The window order Dock Minimize sees."
        case .hotKeys: return "Trigger hotkeys and probe shortcut conflicts."
        case .configCheckpoints: return "Snapshot, diff or reset config sections."
        case .healthChecks: return "Run non-destructive preflight checks."
        case .signing: return "Code signature, entitlements and Gatekeeper."
        case .runtime: return "Process, login item and storage details."
        case .security: return "How Developer Tools unlocks and resets."
        }
    }

    var symbolName: String {
        switch self {
        case .updateState: return "arrow.triangle.2.circlepath"
        case .updateDialog: return "rectangle.badge.checkmark"
        case .updateSchedule: return "clock.arrow.circlepath"
        case .toasts: return "text.bubble"
        case .floatingSurfaces: return "rectangle.on.rectangle"
        case .permissions: return "lock.shield"
        case .modules: return "square.stack.3d.up"
        case .callSimulation: return "phone.connection"
        case .callRouting: return "arrow.triangle.branch"
        case .callTelemetry: return "mic.and.signal.meter"
        case .ocrPipeline: return "text.viewfinder"
        case .ocrSelfCheck: return "qrcode.viewfinder"
        case .eventLog: return "list.bullet.rectangle"
        case .scrollAndPower: return "computermouse"
        case .windowStack: return "square.3.layers.3d"
        case .hotKeys: return "keyboard"
        case .configCheckpoints: return "bookmark"
        case .healthChecks: return "checkmark.shield"
        case .signing: return "signature"
        case .runtime: return "memorychip"
        case .security: return "lock"
        }
    }
}
