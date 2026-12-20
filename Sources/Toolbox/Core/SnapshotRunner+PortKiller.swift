import AppKit
import SwiftUI

@MainActor
extension SnapshotRunner {
    /// Port Killer settings page: first screen (General), min width, General with
    /// Fine-tuning open, the Ports tab with sample listeners, and its empty state.
    static func snapshotPortKillerPage(outURL: URL) {
        let configManager = ConfigManager.shared
        let pkModule = ModuleRegistry.shared.portKiller
        let savedConfig = configManager.config.portKiller
        let prevPorts = pkModule.ports

        // Shortcut on in the page's config only: reloading would register the global hotkey.
        configManager.config.portKiller.enabled = true
        pkModule.replacePortsForTesting(portKillerSamplePorts)

        saveFeaturePageSnapshot(moduleID: "port_killer", file: "module_port_killer", outURL: outURL)
        saveFeaturePageSnapshot(
            moduleID: "port_killer",
            file: "module_port_killer_minwidth",
            outURL: outURL,
            size: NSSize(width: 820, height: 1000)
        )
        saveSettingsTabSnapshot(
            PortKillerSettingsView(module: pkModule, showFineTuning: true),
            file: "module_port_killer_fine_tuning",
            outURL: outURL
        )

        saveSettingsTabSnapshot(
            PortKillerSettingsView(module: pkModule, initialTab: .ports, scansLivePorts: false),
            file: "module_port_killer_ports",
            outURL: outURL,
            height: 1000
        )
        saveSettingsTabSnapshot(
            PortKillerSettingsView(module: pkModule, initialTab: .ports, scansLivePorts: false),
            file: "module_port_killer_ports_minwidth",
            outURL: outURL,
            height: 1000,
            width: 640
        )

        configManager.config.portKiller.favoritePorts = []
        configManager.config.portKiller.enabled = false
        pkModule.replacePortsForTesting([])
        saveSettingsTabSnapshot(
            PortKillerSettingsView(module: pkModule, initialTab: .ports, scansLivePorts: false),
            file: "module_port_killer_ports_empty",
            outURL: outURL,
            height: 620
        )

        configManager.config.portKiller = savedConfig
        pkModule.replacePortsForTesting(prevPorts)
    }

    /// Port Killer menu bar popover.
    static func snapshotPortKillerPopover(outURL: URL) {
        let configManager = ConfigManager.shared

        let pkModule = ModuleRegistry.shared.portKiller
        let prevPorts = pkModule.ports
        let prevFavoritePorts = configManager.config.portKiller.favoritePorts
        let samplePorts = portKillerSamplePorts
        configManager.config.portKiller.favoritePorts = [3000, 5173]
        pkModule.reload(with: configManager.config)
        pkModule.replacePortsForTesting(samplePorts)
        pkModule.popoverState.resetForOpen(ports: samplePorts)
        saveViewSnapshot(
            ZStack(alignment: .topLeading) {
                PortKillerPopoverView(
                    module: pkModule,
                    uiState: pkModule.popoverState,
                    onClose: {}
                )
                .background(Color(nsColor: .windowBackgroundColor))

                PortKillerTooltipBubbleView(text: "Graceful Stop (SIGTERM) on PID 42108 (↩)")
                    .offset(x: 212, y: 114)
            },
            size: NSSize(width: 480, height: 500),
            to: outURL.appendingPathComponent("popover_port_killer.png")
        )
        configManager.config.portKiller.favoritePorts = prevFavoritePorts
        pkModule.reload(with: configManager.config)
        pkModule.replacePortsForTesting(prevPorts)
    }

    /// Sample listeners shared by the settings page and popover snapshots.
    static var portKillerSamplePorts: [ListeningPort] {
        [
            ListeningPort(
                pid: 42108,
                port: 3000,
                processName: "node",
                uid: nil,
                addresses: ["127.0.0.1"],
                executablePath: "/opt/homebrew/bin/node",
                workingDirectory: "/Users/dev/projects/web-app",
                isSystemDaemon: false,
                requiresElevation: false,
                seenInLsof: true
            ),
            ListeningPort(
                pid: 42415,
                port: 5173,
                processName: "vite",
                uid: nil,
                addresses: ["127.0.0.1", "[::1]"],
                executablePath: "/opt/homebrew/bin/node",
                workingDirectory: "/Users/dev/projects/frontend",
                isSystemDaemon: false,
                requiresElevation: false,
                seenInLsof: true
            ),
            ListeningPort(
                pid: 43012,
                port: 8000,
                processName: "python3",
                uid: nil,
                addresses: ["127.0.0.1"],
                executablePath: "/opt/homebrew/bin/python3",
                workingDirectory: "/Users/dev/projects/api-server",
                isSystemDaemon: false,
                requiresElevation: false,
                seenInLsof: true
            ),
            ListeningPort(
                pid: 19204,
                port: 5432,
                processName: "postgres",
                uid: nil,
                addresses: ["127.0.0.1"],
                executablePath: "/opt/homebrew/opt/postgresql/bin/postgres",
                workingDirectory: "/opt/homebrew/var/postgresql",
                isSystemDaemon: false,
                requiresElevation: false,
                seenInLsof: true
            ),
            ListeningPort(
                pid: 19410,
                port: 6379,
                processName: "redis-server",
                uid: nil,
                addresses: ["127.0.0.1"],
                executablePath: "/opt/homebrew/bin/redis-server",
                workingDirectory: "/opt/homebrew/var/db/redis",
                isSystemDaemon: false,
                requiresElevation: false,
                seenInLsof: true
            ),
            ListeningPort(
                pid: 812,
                port: 80,
                processName: "nginx",
                uid: 0,
                addresses: ["*"],
                executablePath: "/opt/homebrew/bin/nginx",
                workingDirectory: "/opt/homebrew/etc/nginx",
                isSystemDaemon: false,
                requiresElevation: true,
                seenInLsof: true
            )
        ]
    }
}
