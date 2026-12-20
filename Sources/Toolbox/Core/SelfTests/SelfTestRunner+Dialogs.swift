import AppKit
import SwiftUI

@MainActor
extension SelfTestRunner {
    /// Colour roles, shared motion, and the dialog layout every dialog is built on.
    static func testColorRolesAndMotion() {
        // Each role is its own colour, and orange belongs to permissions alone.
        let roles: [Color] = [.toolboxPermission, .toolboxWarning, .toolboxDanger, .toolboxSuccess, .toolboxDeveloper, .toolboxInfo]
        expectEqual(Set(roles.map { "\($0)" }).count, roles.count, "Every colour role is distinct")
        expectEqual(Color.toolboxPermission, Color.orange, "Permission is orange")
        expect(Color.toolboxWarning != Color.orange, "Warnings never borrow permission orange")
        for role in roles {
            expect(
                ToolboxTheme.readableAccentText(for: role) != role,
                "Every role has a brightened text colour for dark cards: \(role)"
            )
        }

        // Motion: automated runs skip it; the shake settles at whole numbers.
        expect(ToolboxMotion.isAutomatedRun, "Self-tests count as an automated run")
        expect(ToolboxMotion.animation(reduceMotion: false) == nil, "No motion in automated runs")
        expect(ToolboxMotion.fast < ToolboxMotion.normal && ToolboxMotion.normal < ToolboxMotion.slow, "Durations go fast, normal, slow")
        expectEqual(ToolboxShakeEffect.offset(at: 0), 0, "Shake rests at 0")
        expectEqual(ToolboxShakeEffect.offset(at: 2), 0, "Shake rests after each trigger")
        let peak = stride(from: 1.0, to: 2.0, by: 0.01).map { abs(ToolboxShakeEffect.offset(at: CGFloat($0))) }.max() ?? 0
        expect(peak > 2 && peak <= ToolboxShakeEffect.travel, "Shake moves, within its travel: \(peak)")
        expect(
            abs(ToolboxShakeEffect.offset(at: 1.9)) < abs(ToolboxShakeEffect.offset(at: 1.05)) + 0.01,
            "Shake dies out toward the end"
        )
    }

    static func testDialogsShareLayoutAndCopy() {
        // Copy rules from feature-pages-upgrade-plan.md §2.
        let titles = [
            AccessibilityOnboardingSummary.title,
            DeveloperPinPromptSummary.title,
            SupporterThanksSummary.title
        ]
        let subtitles = [
            AccessibilityOnboardingSummary.subtitle,
            DeveloperPinPromptSummary.subtitle,
            SupporterThanksSummary.subtitle
        ]
        let buttons = [
            AccessibilityOnboardingSummary.notNow, AccessibilityOnboardingSummary.openSettings,
            DeveloperPinPromptSummary.cancel, DeveloperPinPromptSummary.unlock,
            SupporterThanksSummary.done, SupporterThanksSummary.customize
        ]
        let rows = AccessibilityOnboardingSummary.rows.flatMap { [$0.title, $0.detail] }
            + SupporterThanksSummary.perks.flatMap { [$0.title, $0.detail] }
        for line in titles + subtitles + buttons + rows + [AccessibilityOnboardingSummary.privacy] {
            expect(!line.contains("\u{2014}"), "No em dashes in dialog copy: \(line)")
            expect(!line.contains("→"), "No menu paths in dialog copy: \(line)")
        }
        for line in subtitles {
            expect(line.split(separator: " ").count <= 10, "Dialog subtitles stay short: \(line)")
        }
        for line in buttons + AccessibilityOnboardingSummary.rows.map(\.title) + SupporterThanksSummary.perks.map(\.title) {
            let words = line.split(separator: " ").dropFirst()
            let capitalised = words.filter { word in
                guard let first = word.first, first.isUppercase else { return false }
                // Product and feature names keep their capitals.
                return !["Toolbox", "System", "Settings", "Developer", "Tools", "Dock"].contains(String(word))
            }
            expect(capitalised.isEmpty, "Sentence case: \(line)")
        }

        // PIN errors are a state, not matched text.
        expect(DeveloperPinPromptError.wrongPin(remaining: 1).message.contains("1 try left"), "Last try is called out")
        expect(DeveloperPinPromptError.wrongPin(remaining: 3).message.contains("3 tries left"), "Tries left are counted")
        expect(DeveloperPinPromptError.lockedOut(seconds: 30).message.contains("30s"), "Lockout shows the wait")
        expectEqual(DeveloperPinPromptError.lockedOut(seconds: 5).tint, Color.toolboxWarning, "A wait is a warning")
        expectEqual(DeveloperPinPromptError.wrongPin(remaining: 2).tint, Color.toolboxDanger, "A wrong PIN is an error")

        // Every dialog uses its declared width and fits the smallest main window (820×560)
        // inside the host's 24 pt padding.
        let maxHeight: CGFloat = 560 - 48
        let dialogs: [(String, AnyView, CGFloat)] = [
            ("first-run", AnyView(AccessibilityOnboardingModalView(permissions: PermissionsManager.shared)), ToolboxTheme.dialogWidth),
            ("PIN", AnyView(DeveloperPinPromptView(onUnlocked: {}, onCancel: {})), 380),
            ("supporter", AnyView(SupporterUnlockSheet(onCustomize: {}, onDismiss: {})), ToolboxTheme.dialogWidth)
        ]
        for (name, view, width) in dialogs {
            let size = NSHostingView(rootView: view).fittingSize
            expectEqual(size.width, width, "\(name) dialog uses its width")
            expect(size.height > 120 && size.height <= maxHeight, "\(name) dialog fits the smallest window: \(size.height)")
        }

        // One host for every dialog: each one has a case.
        expectEqual(ToolboxDialogID.allCases.count, 3, "First-run, PIN and supporter dialogs share the host")
        expect(ToolboxDialogHost<EmptyView>.entranceScale < 1, "Dialogs grow into place")
    }
}
