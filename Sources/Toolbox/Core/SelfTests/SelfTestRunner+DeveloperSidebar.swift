import AppKit
import SwiftUI

extension SelfTestRunner {
    /// Developer Tools structure: small pages in collapsible groups, and the sidebar's
    /// remembered open/closed state.
    static func testDeveloperSectionsAndSidebar() {
        // Every group has pages; pages are listed group by group, in sidebar order.
        for group in DeveloperGroup.allCases {
            expect(!group.sections.isEmpty, "\(group.title) has pages")
        }
        let ordered = DeveloperGroup.allCases.flatMap(\.sections)
        expectEqual(ordered, DeveloperSection.allCases, "Cases are declared group by group, in sidebar order")
        expect(DeveloperGroup.allCases.allSatisfy { $0.sections.count <= 7 }, "Groups stay short enough to scan")

        // Copy rules: unique sentence-case titles, short subtitles, no em dashes.
        let titles = DeveloperSection.allCases.map(\.title)
        expectEqual(Set(titles).count, titles.count, "Page titles are unique")
        for section in DeveloperSection.allCases {
            let words = section.subtitle.split(separator: " ").count
            expect(words <= 10, "\(section.title) subtitle is \(words) words; keep it to 10 or fewer")
            expect(!section.subtitle.contains("—") && !section.title.contains("—"), "\(section.title): no em dashes")
            expect(section.title.first?.isUppercase == true, "\(section.title) starts with a capital")
        }
        expectEqual(DeveloperSection.toasts.group, .interface, "Toasts is its own Interface page")
        expectEqual(DeveloperSection.permissions.group, .interface, "Permissions sits under Interface")

        // Remembered open groups (an isolated store, never your real one).
        let suite = "com.syed.Toolbox.selftest.devsidebar"
        guard let defaults = UserDefaults(suiteName: suite) else {
            failures.append("Could not create test defaults for the Developer sidebar")
            return
        }
        defaults.removePersistentDomain(forName: suite)
        let state = DeveloperSidebarState(defaults: defaults)
        expect(state.expanded.isEmpty, "Groups start collapsed")
        state.toggle(.system)
        expect(state.isExpanded(.system), "Toggling opens a group")
        expect(DeveloperSidebarState(defaults: defaults).isExpanded(.system), "Open groups are remembered")
        state.reveal(.healthChecks)
        expect(state.isExpanded(.diagnostics), "Selecting a page opens its group")
        state.toggle(.system)
        expect(!DeveloperSidebarState(defaults: defaults).isExpanded(.system), "Closing is remembered too")
        state.setAll(expanded: true)
        expect(state.isAllExpanded, "Expand all")
        state.setAll(expanded: false)
        expect(state.expanded.isEmpty, "Collapse all")
        defaults.removePersistentDomain(forName: suite)

        // A collapsed group's badge: red counts add up and win; else the first status.
        let failing = DeveloperSidebarState.groupBadge([
            (text: "SIM", color: .toolboxDeveloper),
            (text: "2", color: .toolboxDanger),
            (text: "1", color: .toolboxDanger)
        ])
        expect(failing?.text == "3" && failing?.color == .toolboxDanger, "Failure counts add up (got \(String(describing: failing)))")
        let simulating = DeveloperSidebarState.groupBadge([(text: "SIM", color: .toolboxDeveloper)])
        expect(simulating?.text == "SIM", "A simulation shows on its collapsed group")
        expect(DeveloperSidebarState.groupBadge([]) == nil, "Quiet groups show no badge")
    }
}
