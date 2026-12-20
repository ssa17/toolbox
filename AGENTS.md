# Repository Guide (`AGENTS.md`)

Instructions and conventions for human contributors and AI coding agents working on **Toolbox** (`/Users/syed/workspace/apps/toolbox`).

## Architecture & File Organization

- **`Sources/Toolbox/ToolboxApp.swift`**: `@main` entry point (`ToolboxMain`), `--version`, `--self-test`, `--snapshot-ui`, single-instance guard, and `AppDelegate`.
- **`Sources/Toolbox/Core/`**: Cross-cutting services (`ConfigManager`, `ModuleRegistry`, `ToolboxModule` protocol, `PermissionsManager`, `HotKeyManager`, `UpdateManager`, `SelfTestRunner`, `SnapshotRunner`), with domain config models split under `Sources/Toolbox/Core/Config/` and self-test suites split under `Sources/Toolbox/Core/SelfTests/`.
- **`Sources/Toolbox/Modules/<Feature>/`**: Each feature is isolated in its own subdirectory, separating background runtime logic (`*Module.swift`) from SwiftUI views (`*SettingsView.swift`, `*PopoverView.swift`). Keep runtime and UI cleanly separated when modifying or adding features.
- **`Sources/Toolbox/UI/`**: Shared shell chrome, navigation, dashboard, general settings, menu bar controller, JSON config editor, and design primitives in `Theme.swift`.

## UI & UX Conventions

- **Design System (`UI/Theme.swift`)**:
  - Group settings into calm, clearly separated `FeatureSection("TITLE", subtitle: ...)` blocks using `SettingRow` and `Divider()` between rows.
  - Build long main-window pages on `ScrollViewWithTopButton` (`UI/ScrollToTopButton.swift`) instead of a bare `ScrollView`, so they get the floating **Top** button; it hands you the `ScrollViewProxy` for anchor jumps.
- **Feature page layout** (full rules and rationale: `docs/feature-pages-upgrade-plan.md` §2):
  - The first screen (940×820) shows the main action or shortcut. Use tabs (`ToolboxTabbedSettingsPage`) only for two or more separate areas, General first; small pages stay one column.
  - Sub-features get `ToolboxFeatureCard` overview cards; values use chips (`ToolboxChipPicker`, with Custom) and modes use `ToolboxSegmentedControl`, not native `Picker`/`Slider`/`Stepper`/checkboxes. Rarely changed values go in one collapsed **Fine-tuning** `ToolboxDisclosureCard` at the bottom; shortcuts never go there (use `ToolboxShortcutRow` or `ToolboxShortcutQuickRow`).
  - Copy: sentence-case titles, subtitles about 10 words or fewer, no em dashes. Orange only for permissions; at most one prominent button; key actions stay visible but disabled with a tooltip.
  - Permission, paused and error notices come only from the module container (`permissionNeeds(in:)`, `ModuleNotices`); pages never add their own.
  - Page copy and summaries live in a `<Feature>SettingsSummary` enum; deep links map through `<Feature>SettingsTab.tab(focusing:)`; each page has a `SelfTestRunner+<Feature>SettingsLayout.swift` suite and `SnapshotRunner+<Feature>.swift` snapshots.
  - Apply `.pointerCursor()` to every interactive element (`Button`, `Toggle`, `Picker`, `Stepper`, `Menu`, clickable cards, popover rows) so hover feedback works consistently across windows and popovers.
- **Navigation (`UI/MainWindowController.swift`)**:
  - The sidebar toggle (`sidebar.left`) stays fixed in the top-left window toolbar right beside the traffic lights.
  - Subpages show a single `< Back to Dashboard` control and retain the current page when switching away and reopening from the Dock.
- **Feature Detail Container (`UI/ModuleDetailViews.swift`)**:
  - Automatically renders the module header toggle, collapsed-by-default **About This Feature** disclosure header, optional Accessibility permission banner, and `module.makeSettingsView()`.

## Toolchain & macOS Platform Constraints

- **Swift / Xcode CLT Constraints**: Builds may run under Apple CommandLineTools without full Xcode (`SwiftUIMacros` / `XCTest.framework` unavailable):
  - **Do not use `@Observable` macro** in SwiftUI views—use `ObservableObject` with `@Published` and `@ObservedObject`.
  - **Do not import `XCTest`**—add all automated assertions to `SelfTestRunner.swift` and run `./build/Toolbox.app/Contents/MacOS/Toolbox --self-test`.
- **Non-activating Popovers (`Modules/Clipboard/ClipboardModule.swift`, `Modules/PortKiller/PortKillerModule.swift`)**:
  - Keep `hidesOnDeactivate = false` and `acceptsMouseMovedEvents = true` on `.nonactivatingPanel` popovers, and pair `NSEvent.addGlobalMonitorForEvents` with `NSEvent.addLocalMonitorForEvents` so outside clicks dismiss popovers both inside other apps and inside Toolbox's own windows.
  - Host popover SwiftUI views in `PointerCursorHostingView` (`UI/Theme.swift`) rather than raw `NSHostingView` so AppKit `cursorUpdate` and SwiftUI `layout()` passes don't drop `.pointerCursor()` back to `.arrow`. Keep hover tooltips in a separate `ignoresMouseEvents = true` child `NSPanel` instead of the popover's SwiftUI `ZStack` so tooltip show/hide never mutates the popover view hierarchy or flashes the cursor.
- **Scroll Inversion (`Modules/ScrollDirection/ScrollInversionTap.swift`)**:
  - Run the session-level `CGEventTap` for `scrollWheel` on a dedicated background queue + run loop (never the main run loop), keep the handler side-effect free, and re-arm on `tapDisabledByTimeout`/`tapDisabledByUserInput`.
  - Classify scroll events with `kCGScrollWheelEventIsContinuous`: non-zero = pixel-based (trackpad / high-resolution mice), zero = line-based (classic mouse wheels). The line delta fields are the *master*: writing one re-derives the pixel and fixed-point mirrors, so negate mirrors first and the line fields last; on pixel-based events never write the line fields (it would destroy the high-resolution value). Full write-up: `docs/scroll-direction.md`.
- **Live Window Stack (`Modules/DockMinimize/DockMinimizeModule.swift`)**:
  - Query live z-order via `CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)` rather than relying only on async workspace notifications, and transfer focus using `NSApp.yieldActivation(to:)` + `kAXFrontmostAttribute` + `activate()`.

## Debugging, Anti-Loop & Modularity Rules

1. **2-Strike Anti-Loop Rule:** If the same test fails twice after edits, stop re-reading production code. First run `git diff` on the failing test file to verify the assertions are not self-contradictory; then check the exact `[Suite @ File:Line]` and actual vs. expected values (prefer `expectEqual`, or add temporary targeted probes) before editing production code again.
2. **Filtered Test Iteration:** Iterate with `./build/Toolbox.app/Contents/MacOS/Toolbox --self-test <Substring>` (list suites with `--self-test --list`) for sub-second feedback, and always run the unfiltered `--self-test` before finishing.
3. **Isolated Test Scenarios:** Instantiate a fresh module/state object per scenario in self-tests rather than chaining mutations across one long function.
4. **Explicit State Machines:** Model mutually exclusive runtime states with an `enum` (e.g., `KeepAwakeSessionKind?`) rather than overlapping booleans.
5. **File-Size Hygiene:** Keep Swift files focused and self-contained (aim for <1,000 lines). Put new self-tests in `Sources/Toolbox/Core/SelfTests/SelfTestRunner+<Feature>.swift` and new config models in `Sources/Toolbox/Core/Config/`.

## Release & Changelog Rules (Invariants)

1. **Keep release history:** `fastlane release` creates a GitHub release (`v<version>`); never delete old releases or tags (the GitHub Releases page is the public history). `releases/appcast.xml` carrying only the latest entry is intentional and separate.
2. **Log user-visible changes (`.agents/skills/changelog/SKILL.md`):** Every user-visible change gets a bullet in `CHANGELOG.md` under `## [Unreleased]` at commit time (in the same commit), and pending entries are summarized before `fastlane release` so the Sparkle "what's new" dialog stays concise.
3. **Never advertise an update that isn't strictly newer:** `UpdateManager` compares versions via `UpdateManager.isNewerVersion` before setting `pendingUpdateVersion`, and all update indicators (sidebar badge, dashboard banner, status bar menu button, Settings card) read from that guarded property.
4. **Reference docs:** See [`docs/feature-roadmap.md`](docs/feature-roadmap.md) (rollout overview + shared checklist; per-feature specs live in [`docs/feature-specs/`](docs/feature-specs/)), [`docs/distribution-guide.md`](docs/distribution-guide.md) (release pipeline & release notes), [`docs/testing.md`](docs/testing.md) (test & snapshot loop), [`docs/scroll-direction.md`](docs/scroll-direction.md) (scroll event tap details), and [`.agents/skills/changelog/SKILL.md`](.agents/skills/changelog/SKILL.md) (commit/release changelog skill).

## Build, Signing, Notarization & Testing

See **[`docs/testing.md`](docs/testing.md)** for the full iterative debugging, isolated configuration (`TOOLBOX_CONFIG_DIR`, `--self-test`), and visual UI snapshot (`--snapshot-ui`) workflow.

> **Signing & TCC Permission Invariant:**
> - **Never overwrite or ad-hoc sign `./build/Toolbox.app`** (`codesign -s -` or `--allow-adhoc`). Switching `./build/Toolbox.app` between `Developer ID Application` and ad-hoc changes its Designated Requirement (`TeamIdentifier` vs `cdhash`) and breaks macOS Accessibility/Screen Recording TCC permissions. `scripts/build-app.sh` refuses `--allow-adhoc` on `./build/Toolbox.app`; for sandboxed/no-Keychain builds use an isolated path instead: `APP_BUNDLE=.work/Toolbox-dev.app ./scripts/build-app.sh --fast --allow-adhoc`.
> - **Always build and sign through `./scripts/build-app.sh`** — never hand-assemble or run raw `codesign` in-place against `./build/Toolbox.app` while `Toolbox` is running. Exposing an unsigned bundle at `./build/Toolbox.app` triggers the running app's TCC poll + Gatekeeper scan write locks and intermittent `codesign` `Input/output error` (`EIO`). `build-app.sh` stages, strips detritus, signs inside-out, and verifies signatures in a hidden sibling directory before atomically swapping `./build/Toolbox.app`.
> - **Never launch `./build/Toolbox.app` if signing or signature verification fails** — fix signing first so the live app never runs with a broken or downgraded signature.

Always follow these steps **in order** before finishing:

1. **Build & sign** (inside-out in staging + verified before atomic swap):
   - Fast debug iteration:
     ```bash
     ./scripts/build-app.sh --fast
     ```
   - Final release build & notarization (requires `Developer ID Application` cert and `notary-profile` keychain profile):
     ```bash
     pkill -x Toolbox 2>/dev/null || true
     ./scripts/build-app.sh --notarize
     ```
2. **Confirm valid Developer ID signature** (`build-app.sh` verifies this automatically; re-check after any manual/post-build step):
   ```bash
   codesign --verify --deep --strict ./build/Toolbox.app
   codesign --verify --strict ./build/Toolbox.app/Contents/Library/Updater.app
   codesign -dvv ./build/Toolbox.app 2>&1 | grep -E 'Authority=|TeamIdentifier=|Signature='
   # Expected: Authority=Developer ID Application: ... and TeamIdentifier=5N87BS9C8P (never Signature=adhoc or TeamIdentifier=not set)
   ```
   For `--notarize`, also run the Gatekeeper check:
   ```bash
   spctl --assess --type execute --verbose ./build/Toolbox.app
   ```
3. **Run automated checks**:
   ```bash
   ./build/Toolbox.app/Contents/MacOS/Toolbox --self-test
   ./build/Toolbox.app/Contents/MacOS/Toolbox --snapshot-ui .work/snapshots   # when UI changed
   ```
4. **Restart the live app cleanly and verify the new process** (so the running PID never stays mapped to a deleted `.Toolbox.app.old.*` bundle):
   ```bash
   pkill -x Toolbox 2>/dev/null || true
   open ./build/Toolbox.app
   pgrep -fl Toolbox
   ```
