# Permission Drag Guide: Feature Spec

> **Status:** Phases 1 and 4 done (drag card, shared motion); Phase 3 partly done (first-run dialog restyled, stepped setup still planned); Phase 2 planned · **Area:** `Core/PermissionsManager*`, new `UI/PermissionHelper/` · **Parent:** [Toolbox Feature Roadmap](../feature-roadmap.md)

### Purpose & User Value
Granting Accessibility, Input Monitoring or Screen Recording is the hardest step in Toolbox's setup. Today we open System Settings and show a toast, and the user has to find Toolbox in the list on their own. If the entry is missing (fresh install, moved bundle, stale TCC row), the user is stuck.

This spec copies the *technique* OpenBot (v0.92, an Electron app) uses, rebuilt natively. When System Settings opens on a privacy pane:

1. A small floating card sits at the bottom of the System Settings window. It holds a **draggable Toolbox icon**.
2. A click-through **guide overlay** loops an animation over the Settings list: Toolbox's icon lifts out of the card, a dotted trail grows upward, and a highlight box fades in where the app should land.
3. The user drags the icon into the list. macOS adds Toolbox, the card sees the grant (1 s poll) and changes to a green check, "Accessibility is on", and closes.

We reuse the idea and the timing, not OpenBot's code or art (their pointing hand is a bundled image, `robot-hand-free.webp`).

---

### How OpenBot does it (findings from `/Applications/OpenBot.app`)

Taken from the compiled `app.asar` (`out/main/index.js`, `out/renderer/assets/helper-*.js`, `styles-*.css`).

| Piece | OpenBot implementation | Notes |
|---|---|---|
| **Open the pane** | `x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Accessibility` / `?Privacy_ScreenCapture`, then `permissionHelp.show(permission)` | Same URLs Toolbox already uses (`PermissionsManager.swift:11-30`). |
| **Find System Settings** | `CGWindowListCopyWindowInfo(onScreenOnly \| excludeDesktop)` via FFI. It takes the first layer-0 window ≥320×200 and keeps it only if `proc_pidpath(owner)` is `/System/Applications/System Settings.app/...` and the window is ≥560×440. It keeps `windowId` and `CFHash(title)`. | It only acts when Settings is the **frontmost** normal window. If the window ID or title hash changes (pane switched or window closed), the guide closes. |
| **Help card window** | Frameless, transparent, no shadow, `alwaysOnTop("floating")`, `acceptFirstMouse`, `showInactive()` (never steals focus). 356×164 pt. | Placed centered under the **list column** (`settings.x + (width + 243 − 20)/2`), with its top 44 pt above the Settings window's bottom edge, clamped to the work area. |
| **The drag** | Renderer `dragstart` → IPC → main `webContents.startDrag({ file: <own .app path>, icon: 48×48 app icon })`. | This is a **real file drag of the app bundle**. System Settings' privacy lists accept `.app` drops and add the app. A plain click reveals the bundle in Finder instead. |
| **Guide overlay** | Second window: `type: panel`, transparent, `setIgnoreMouseEvents(true)`, floating level. Its bounds cover the list area: `x = settings.x + 243`, `y = settings.y + {accessibility: 88, screen-recording: 112}`, `width = settings.width − 263`, down to the help card. | The offsets are **hardcoded** per pane. It hides itself if the computed list is shorter than 210 pt or its center doesn't line up with the card's center. It re-checks geometry every 180 ms, or every 750 ms once loaded with no Settings window, and gives up 2.5 s after start if Settings never appears. |
| **Guide animation** | Pure CSS, a single `3200ms infinite` loop with 4 synchronized keyframe tracks: **lift** (icon rises from the card to the list top, 9–58 %, then fades), **trail** (dotted 3 px line, `scaleY 0.06→1` from the bottom, 15–51 %), **arrive** (target box with a gradient fill and top-down mask, opacity 0→0.36→1, peaking at 49–58 %), **point** (hand swings −72 px, 24°→0°). Easing `cubic-bezier(0.42,0,0.18,1)`. | `prefers-reduced-motion: reduce` hides the flight and shows a static arrow. |
| **Grant detection** | Card polls every **1000 ms** and on window focus. On grant: the drag card turns into a `✓ Done` pill (`scale 0.8→1`, 240 ms ease-out), title "Accessibility is on". The guide hides when the drag starts and when the permission is granted. | Screen Recording closes the card automatically. Accessibility waits for Done. |
| **Copy** | "Turn on {permission}" · "Turn on the switch next to {name}." · "If it’s missing, drag the app into the list." · "If macOS asks, quit and reopen {name}." | Short, sentence case. It already fits Toolbox's copy rules. |
| **Motion tokens** | `ease-out = cubic-bezier(0.23,1,0.32,1)`, `normal = 160ms`, `overlay = 240ms`. Card hover lifts `translateY(-2px)`, press `scale(0.96)`. | Other onboarding touches: step transitions fade with `blur(6px)`, check marks draw on with `stroke-dashoffset`, confetti on finish. |

---

### What Toolbox already has (to build on, not replace)
- `PermissionsManager` already tracks the system prompt, the awaiting-grant state with fast polling, `bringSystemSettingsToFrontIfOpenBehindToolbox()`, the return-to-app toast, and `resetAndRegrant*` via `tccutil`.
- Window-listing pattern in `DockMinimizeModule` (`CGWindowListCopyWindowInfo` with `.optionOnScreenOnly, .excludeDesktopElements`).
- Non-activating panel pattern plus `PointerCursorHostingView` (Clipboard / Port Killer popovers).
- `ToolboxMotion.isAutomatedRun` (skip motion in self-test and snapshots), `SettingsDisclosure` stagger, and `HUDToast`.
- Entry points: `AccessibilityOnboardingModalView` (`DashboardView.swift:749`), `ModulePermissionBanner`, `SettingsPermissionCards`, and the menu bar.

---

### Plan

#### Phase 1: Floating drag card (core value)
**New files**
- `Core/SystemSettingsWindowLocator.swift`: a pure, testable snapshot of System Settings' frontmost window. It filters `CGWindowList` entries by layer 0, owner bundle `com.apple.systempreferences` (through `NSRunningApplication(processIdentifier:)`), and minimum size, and returns `frame` (converted from CG top-left to AppKit coordinates **using the screen that contains the window**), `windowNumber` and `title`. The geometry math is split into a `static func` that takes a fake window list and screens.
- `UI/PermissionHelper/PermissionHelperPanelController.swift`: one `NSPanel` (`.nonactivatingPanel`, `.borderless`, `level = .floating`, clear background, `hidesOnDeactivate = false`, `becomesKeyOnlyIfNeeded`, `collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .transient]`). It is placed with a port of `permissionPanelBounds`. It tracks Settings on a 180 ms timer while open and stops when the panel closes.
- `UI/PermissionHelper/AppBundleDragSourceView.swift`: an AppKit `NSView` that implements `NSDraggingSource`. `mouseDragged` → `beginDraggingSession(with: [NSDraggingItem(pasteboardWriter: Bundle.main.bundleURL as NSURL)])`, using the 48 pt app icon as the drag image, `.copy` / `.link` operation, `outside` context. A click without a drag → `NSWorkspace.shared.activateFileViewerSelecting([bundleURL])`. Wrap it in `NSViewRepresentable`. SwiftUI's `.onDrag` is less reliable from a non-activating panel.
- `UI/PermissionHelper/PermissionHelperView.swift`: SwiftUI card in the app's feature-card grammar. The header has a 32 pt tinted icon tile (the same symbol as the Settings & About permission row), the permission name with a `StatusBadge` ("Not granted" / "Granted"), a one-line detail and a quiet ×. The main row is a dashed orange drop-style well with Toolbox's icon and name, the caption "Not in the list? Drag it in.", and an arrow that drifts up toward the list. The footer strip has a status dot that pulses while it waits and an accent "Show in Finder ›" link. When the permission is granted, the well swaps for a green row whose check draws on (trim), the badge turns green, and the footer link becomes "Done ›". Both states share one height, so the panel never resizes. Looping motion runs only while the panel is on screen, and is off with Reduce Motion and in automated runs. The panel rises 10 pt while it fades in. Copy lives in `PermissionHelperSummary`.
- `UI/DeveloperPermissionsView.swift`: Developer › Permissions, a page of its own. **Grants** has one row per permission with the live badge, the real macOS state, and a Live / Granted / Not granted override. **Drag card** has a permission picker, "Open with card", "Play granted" and Close, plus the card's live state. **First-run prompt** has the explainer preview, the Dashboard banner and the seen flag. Overrides for all three permissions count toward the sidebar's SIM badge and are cleared by Reset Simulations.

**State machine** (per AGENTS.md rule 4), as built in `PermissionHelperLayout.swift`:
```swift
enum PermissionHelperPhase: Equatable {
    case waitingForSettings          // pane opened; card not shown until Settings is in front
    case showing                     // card under the app list
    case dragging                    // drag session active; card stays even if Settings loses the front
    case granted                     // check draws on, then the card closes after 1.8 s
}
```

**Wiring** (as built)
- `PermissionsManager.openSystemSettings(primaryURL:fallbackURL:)` (`PermissionsManager+System.swift`) calls `PermissionHelperPanelController.shared.show(_:)` for every privacy pane it opens, so every "Grant access" path gets the card. The two macOS prompt monitors in `PermissionsManager.swift` call it too, since the system prompt can open the pane itself.
- Grant comes from `PermissionsManager.isGranted(_:)`, plus an uncached probe once a second while the card is up (Input Monitoring and Screen Recording are cached per process).
- Close on: grant (after 1.8 s with the check), the × or "Done ›", System Settings quitting (at once), Settings staying out of front for 180 s, a different Settings window or pane (window number, or a title change after the first second), or Settings never coming to the front within 6 s of opening. No Esc: the panel never takes key focus, so it can't receive keys without pulling focus from System Settings.
- Closing fades out over `ToolboxMotion.fast`; hiding because another window came in front is instant.
- Not built yet (planned):
  - Order the grant toast after the card: today `returnToAppAfterGrant()` shows its toast while the card is still lingering with its check.
  - Chain permissions in one card: when Accessibility is granted with the card open, switch it in place (with a fade) to Input Monitoring if that is still needed. Today the card closes after the grant.

#### Phase 2: Animated guide overlay
- `UI/PermissionHelper/PermissionGuideOverlayController.swift`: a second borderless `NSPanel`, `ignoresMouseEvents = true`, same level, frame = list rect.
- `PermissionGuideOverlayView.swift`: a single `TimelineView(.animation)` drives one 3.2 s loop. Each track maps loop progress through a keyframe table (a small `KeyframeTrack` helper using piecewise interpolation with the `(0.42, 0, 0.18, 1)` cubic): target box (rounded rect, 2 pt accent stroke, gradient fill masked top-down), dotted trail (`Path` with a `StrokeStyle(dash:)`, scaled from the bottom), flying app icon (scale 0.9→1, rises, fades), and an SF Symbol `hand.point.up.left.fill` swing in place of OpenBot's bitmap hand. We use a timeline instead of `keyframeAnimator` so all tracks stay in sync and Reduce Motion can freeze it.
- Accent color: Toolbox accent, not orange. Orange stays for permission chrome only.
- Reduce Motion (`NSWorkspace.shared.accessibilityDisplayShouldReduceMotion`) shows a static upward arrow plus the target box. `ToolboxMotion.isAutomatedRun` renders a fixed mid-loop frame for snapshots.
- **List offsets per pane**, in a table keyed by `ModulePermissionNeed.Kind` and major macOS version. OpenBot's numbers (`left 243, right 20, top: accessibility 88, screen recording 112`) are the starting point. **Input Monitoring has no OpenBot value, so we must measure it.** Keep OpenBot's sanity checks: hide the guide if the list height is under 210 pt or the centers don't line up. The drag card still works without the guide.

#### Phase 3: Onboarding refresh (the "other animated things")
Done so far: the first-run dialog is a `ToolboxDialog` with sentence-case copy, three short feature rows, a one-line privacy note, and one prominent "Open System Settings" that hands off to the drag card. Still planned:
Replace `AccessibilityOnboardingModalView` with a short stepped setup sheet:
- One row per needed permission (from `ModulePermissionNeed` for enabled modules): pending → in progress (soft pulse) → granted (check mark **draws on** via `.trim(from:to:)` over 240 ms, then a `scale 0.8→1` pop).
- A small inline looping illustration of the drag (the same `PermissionGuideOverlayView` with a mock Settings list) so users know what to expect before Settings opens.
- Steps change with a fade plus a 6 pt blur (`.blur` + `.opacity` transition), plain fade under Reduce Motion.
- Bring the copy in line with the conventions: sentence case, ≤10-word subtitles, and the long "100% Local · …" line shortened. One prominent button ("Continue").
- When all permissions are granted, finish with a single calm success state (check + "Toolbox is ready"). No confetti, to match the recent "calmer UI" direction.

#### Phase 4: Shared motion tokens (done)
- `UI/ToolboxMotion.swift`: one ease-out curve `(0.23, 1, 0.32, 1)`, `fast` 0.16 s, `normal` 0.24 s, `slow` 0.32 s, `animation(_:reduceMotion:)` (nil in automated runs, a short fade with Reduce Motion), the same curve for AppKit, and `.toolboxShake(trigger:)`. The drag card, the dialog host and the PIN prompt use them; other call sites move over when they are next touched.
- `UI/ToolboxDialog.swift`: `ToolboxDialog`, `ToolboxDialogHost` (backdrop fade, dialog rises 8 pt from 97 %), `.toolboxSurface(tint:)`, `ToolboxIconTile`, `ToolboxCloseButton`.
---

### Tests (`SelfTests/SelfTestRunner+PermissionHelper.swift`)
- Locator: a fake window list picks only a layer-0 System Settings window above the size threshold, ignores Toolbox's own windows, and returns `nil` when another app's window is in front.
- Coordinates: CG→AppKit conversion on a **multi-display fixture** (secondary screen left of / above the primary, different heights). The user's work Mac has extended displays this dev Mac can't reproduce, so this is the main protection.
- Placement: the card is centered under the list and clamped inside `visibleFrame` on every edge, including a display left of the primary. Phase 2, when built: reject the guide when the list is under 210 pt.
- Phase transitions (built): `waitingForSettings → showing → dragging → granted`, hide and keep while dragging, a Settings window or pane change → close, the 6 s startup grace, and granted-before-shown → close.
- Copy rules and the card's size (both states share one height).
- Phase 2, when built: guide keyframe interpolation at 0, 9, 15, 51, 58, 66, 100 %.
- Snapshots (`SnapshotRunner+PermissionHelper.swift`): card for Accessibility, Input Monitoring, and granted. Overlay frame and onboarding steps come with Phases 2 and 3.

### Manual verification (must be done on a real Mac)
1. `tccutil reset Accessibility <bundle id>` (or use **Reset & Regrant**), then open from the Dashboard banner. The card appears under the list, dragging the icon adds Toolbox, and the card turns into a check and closes. (The looping guide overlay arrives with Phase 2.)
2. Find out **whether dropping the app also turns its switch on** on this macOS version. OpenBot's copy still says "Turn on the switch next to OpenBot", which suggests it may not always. Adjust the copy to match.
3. Repeat for Input Monitoring and Screen Recording, and measure the Input Monitoring list top offset.
4. Move or resize System Settings: the card follows (and the guide, once Phase 2 is built). Switch the pane: the card closes. Quit Settings: the card closes at once. Open a pane and never bring Settings forward: the card gives up after 6 s.
5. Reduce Motion on: static arrow. Dark and light mode.
6. A secondary display left of / above the primary (on the work laptop).

### Risks & open questions
- **Hardcoded System Settings geometry** can change between macOS releases. Mitigations: per-version table, the sanity checks above, and the drag card works without the guide. We can't use AX to find the list, because the user hasn't granted Accessibility yet.
- **Dropping into the list on macOS 15+**: needs to be confirmed per pane. If a pane ever stops accepting drops, the card's click-to-reveal-in-Finder still helps.
- **Dev builds**: `Bundle.main.bundleURL` is whatever is running (`./build/Toolbox.app` or `.work/Toolbox-dev.app`). That is correct, because TCC keys on the running bundle's signature.
- **Focus**: the panel must never activate Toolbox, or System Settings drops behind it, the same bug `bringSystemSettingsToFrontIfOpenBehindToolbox()` already works around.
- File size: keep files focused and well under the repo's 1,000-line limit (the largest new file, `PermissionHelperView.swift`, is about 400 lines). `PermissionsManager.swift` is at 999 lines after its two one-line hooks; any further wiring goes in a new `PermissionsManager+Helper.swift`.

### Suggested order
Phase 1 alone delivers most of the value and can ship on its own. Phase 2 is the "wow" part but carries the geometry risk. Phases 3–4 are polish and can follow in a separate change.
