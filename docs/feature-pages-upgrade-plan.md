# Feature pages upgrade plan

2026-12-19. Based on `feature/key-cap-shortcuts` at `24bf199`. Revised after an outside review (fixes folded into S1, S2, S6, S8, 5.7, 5.13 and §10; open decisions resolved in §10). Execution notes in §11.

**Goal:** bring every remaining feature page up to the calmer layout that **Window Snapper** and **Clipboard History** now use. Every feature stays. There is less on screen at once, the main thing comes first, and details are one click away.

| # | Page | Size | Shape after the upgrade |
|---|---|---|---|
| 1 | Scroll Direction | S | single column |
| 2 | Keyboard Lock | S | single column |
| 3 | Dock Click to Minimize | S | single column |
| 4 | Screen OCR | S | single column |
| 5 | Keep Awake | M | single column |
| 6 | Finder Enhancer | M | tabs: General · Auto-Quit |
| 7 | Window Switcher | M | single column |
| 8 | Custom Commands | M | single column (list) |
| 9 | Port Killer | M | tabs: General · Ports |
| 10 | Image Studio | L | tabs: General · Output · Saving |
| 11 | Quick Screenshot | L | tabs: General · Editor · Saving |
| 12 | Call Controls | XL | tabs: General · Shortcuts · Call Apps · Audio |
| 13 | Hyper Key section (Keyboard Shortcuts hub) | S | one section |

Out of scope: Dashboard, Settings & About, the rest of the Keyboard Shortcuts hub, the JSON config editor, and Support. They can reuse the same parts later.

---

## 1. Summary

- Twelve sidebar pages and the Hyper Key section still use the old "show everything" layout. The noisiest are **Call Controls** (7 sections, 398 words of subtitles, one subtitle 54 words long), **Quick Screenshot** (20 rows), **Image Studio** (17 rows), **Window Switcher**, **Keep Awake** and **Finder Enhancer**.
- Most of the noise comes from a few patterns repeated across pages: permission banners each page builds for itself, an orange "paused" card, big on/off shortcut cards placed first, the Hyper Key tip on 12 pages, tall shortcut recorders, three copies of the same excluded-apps list, and native macOS controls mixed with Toolbox controls. **Phase 0 fixes those once, in shared code.** After that, each page is mostly layout and copy.
- Order: Phase 0 (shared parts) → small pages → medium pages → large pages → cleanup.
- Nothing is removed. Each page section below has a **setting map** that gives every config field a new home. The only config change is one new flag for dismissing the Hyper Key tip, decoded leniently so older config files still load.

---

## 2. The page grammar (what the two finished pages established)

These are the rules every upgraded page follows. After Phase 1 proves them, they go into `AGENTS.md` (see S11).

| # | Rule | In practice |
|---|---|---|
| G1 | **The first screen says how to use the feature.** The container header already says what it is and whether it is on; the page's first block gives the main shortcut or main action. | At 940×820 pt the main controls are visible without scrolling. |
| G2 | **Tabs only when a page has two or more separate areas.** General comes first. | Full-width `ToolboxSegmentedControl` inside `ViewThatFits`: icon + label, then label only, then icon only. Small pages stay one column. |
| G3 | **Overview cards for sub-features** (`ToolboxFeatureCard`). | Icon, title, one-line detail, inline switch, optional quick row, and a footer with a one-line status summary plus "Customize ›" that opens the tab. |
| G4 | **Pick the lightest control for each choice.** | Chips (`ToolboxPresetChip`) for values, with "Custom" revealing a number field. `ToolboxSegmentedControl` for 2–4 modes. Picture cards only when the picture explains the choice. |
| G5 | **One collapsed "Fine-tuning" disclosure** (`ToolboxDisclosureCard`) at the bottom of a page or tab. | For values most people never change. Its summary line lists the current values. |
| G6 | **When a sub-feature is off, say so calmly.** | `ToolboxOffNotice` (neutral, "Turn On") at the top of that tab; the settings below stay editable. |
| G7 | **Short copy.** | Titles in sentence case. Subtitles around 10 words or fewer: what it does, plus at most one line of why. Longer detail goes behind a disclosure. No em dashes. The self-test in `SelfTestRunner+MenuBarAndUpdates.swift:417` only covers module copy (tagline, about, tips, status, Dock action explanations); for settings-view text this rule is checked in review and by the grep in §8. |
| G8 | **Color and emphasis.** | Orange only for permissions. Use the colour roles in `UI/ToolboxColorRoles.swift` (`.toolboxPermission`, `.toolboxWarning` yellow, `.toolboxDanger`, `.toolboxSuccess`, `.toolboxDeveloper`, `.toolboxInfo`) for status and notices, and `module.attentionTint(in:)` for status dots. Not roles: module identity colours (`accentColor`, e.g. Keep Awake's orange), the brand blue (`ToolboxTheme.accentBlue`), and prominent button tones (`ToolboxProminentTone`), which keep their own tuned fills. At most one prominent button per page, for its main action; everything else uses `.toolboxSecondary()`. Main actions stay visible but disabled, with a tooltip, rather than hidden. |
| G9 | **Shortcuts are never hidden in Fine-tuning.** | They sit in a "Shortcut" section on General, or on a Shortcuts tab. The `.shortcuts` deep link lands there. |
| G10 | **Summaries live in model code.** | `<Feature>SettingsSummary` enums (like `ClipboardSettingsSummary`), covered by self-tests. |
| G11 | **Deep links still land.** | `<Feature>SettingsTab.tab(focusing:)` maps a `ModuleFocusAnchor` to a tab; a disclosure holding the anchor opens and flashes. |
| G12 | **Every page is tested.** | A `SelfTestRunner+<Feature>SettingsLayout.swift` suite (tab order, focus mapping, summaries, presets) and one snapshot per tab. |
| G13 | **Dialogs and motion.** | In-window dialogs (first-run Accessibility, Developer PIN, supporter thank-you) are a `ToolboxDialog` (`UI/ToolboxDialog.swift`) shown by `ToolboxDialogHost` over the main window, which disables and hides what is behind it: icon tile, title with an optional status badge, short subtitle, content, footer with one prominent button. Floating cards use `.toolboxSurface(tint:)`. The update window stays its own `NSWindow` (Sparkle drives it, and it can appear without the main window) but uses the app colours, `toolboxFont`, shared buttons and badge, and the same entrance. Motion comes from `ToolboxMotion` (one ease-out curve; `fast` 0.16 s, `normal` 0.24 s, `slow` 0.32 s; `.toolboxShake(trigger:)` for rejected input), which skips motion in automated runs and falls back to fades with Reduce Motion. Toasts (`HUDToast`) name a tone (`.success`, `.info`, `.warning`, `.permission`, `.error`, `.neutral`, or `.accent(featureColor)` for a feature's own "done"), never a raw colour; only a toast the user can act on gets a button (`HUDToastAction`, e.g. `.turnOn(kind)`), which makes it a clickable card. |

---

## 3. Where the other pages stand today

Counted from source at `24bf199`. "Header switch" means the container shows an on/off switch; pages without one use `enabled` to mean "global shortcut is on".

| Page | Lines | Sections | Rows | Switches | Subtitle words | Longest subtitle | Header switch |
|---|---:|---:|---:|---:|---:|---:|---|
| Scroll Direction | 305 | 2 | 0 | 0 | 70 | 18 | yes |
| Keyboard Lock | 166 | 2 | 3 | 1 | 70 | 13 | no |
| Dock Click to Minimize | 371 | 3 | 2 | 1 | 62 | 15 | yes |
| Screen OCR | 358 | 3 | 6 | 4 | 88 | 14 | no |
| Keep Awake | 517 | 5 | 8 | 2 | 166 | 37 | yes (= after every wake) |
| Finder Enhancer | 647 | 3 | 10 | 6 | 165 | 20 | yes |
| Window Switcher | 583 | 3 | 11 | 6 | 172 | 22 | yes |
| Custom Commands | 675 | 3 | 1 | 4 | 23 | 17 | yes |
| Port Killer | 708 | 4 | 4 | 2 | 112 | 17 | no |
| Image Studio | 435 | 5 | 17 | 9 | 237 | 22 | no |
| Quick Screenshot | 520 | 3 | 20 | 7 | 253 | 35 | no |
| Call Controls | 1,880 | 7 | 13 | 10 | 398 | 54 | yes |
| Hyper Key section | 265 | 2 | 3 | 1 | 58 | 20 | (in hub) |
| *Clipboard History (done, 4 tabs)* | *876* | *9* | *12* | *1* | *82* | *10* | *yes* |
| *Window Snapper General (done)* | *904* | *3* | *9* | *3* | *52* | *9* | *yes* |

### Problems shared by many pages

| # | Problem | Where |
|---|---|---|
| P1 | **Each page builds its own permission UI.** | Call Controls inline Accessibility banner (`CallControlsSettingsView.swift:250`). Screen Recording rows with an orange badge, orange button and "Open Settings" in Screen OCR (`ScreenOCRSettingsView.swift:134`), Quick Screenshot (`QuickScreenshotSettingsView.swift:116`) and Window Switcher (`WindowSwitcherSettingsView.swift:171`), each backed by its own `screenRecordingGranted` on the module. Hyper Key has its own banner. The container type-casts to `ScreenOCRModule` / `QuickScreenshotModule` to pick the badge color (`ModuleDetailViews.swift:39`). |
| P2 | **The "Toolbox is Paused" card is orange** with an orange prominent "Resume Toolbox" button, so it reads like a permission prompt. | `ModuleDetailViews.swift` |
| P3 | **An optional on/off shortcut is the first and biggest thing on the page.** | `FeatureToggleShortcutCard` on Dock, Keep Awake and Scroll Direction. |
| P4 | **The Hyper Key tip shows on 12 pages** whenever Hyper Key is off: the 10 in scope plus Clipboard and Window Snapper (9 direct `HyperKeyHintStrip` calls, 3 more through `FeatureToggleShortcutCard`). | `HyperKeyHintStrip` (`ShortcutRecorderView.swift:608`). |
| P5 | **The recorder's Basic / Advanced / Key ▾ header doubles row height.** It is worst in repeated rows. | Custom Commands rows, Call Controls app cards. |
| P6 | **The same excluded-apps list is built three times**, and three more places have their own app picker. | Dock, Window Switcher and Finder auto-quit lists; Custom Commands "Choose App…", Call Controls "Add Call App…", Window Snapper profile editor. |
| P7 | **Native controls sit next to Toolbox controls.** | Segmented and menu `Picker`s, `Slider`s, `Stepper`s, `.checkbox` toggles, `.bordered` buttons, native `Menu`s, `DisclosureGroup`. |
| P8 | **Large picture-card grids for a single setting.** | Dock (4), Port Killer (2), Keep Awake (3), Call Controls scope (3), Scroll Direction (2). |
| P9 | **Live data panels mixed into settings.** | Port Killer's live port list (with polling), Screen OCR's recent captures, Custom Commands' last output, Call Controls' live status and device lists, Scroll Direction's test pad, Keep Awake's live stats. |
| P10 | **Title Case rows, long subtitles, two-line taglines.** | Subtitles up to 54 words; taglines up to about 25 words. |
| P11 | **Several disclosure styles.** | Finder's inline "Advanced" rows, Window Switcher's custom excluded-apps disclosure, Call Controls' `DisclosureGroup`. |
| P12 | **Too much emphasis.** | Several prominent buttons on one page. Keep Awake's orange accent makes its main controls look like permission prompts. Runtime errors (`module.lastError`) appear in an orange card on Dock, Finder and Window Switcher. |
| P13 | **The two finished pages duplicate code.** | Tab bar, `applyPendingFocus`, `openTab`, `settingsSwitch`, and two hand-built quick rows (`autoPasteQuickRow`, `displayConnectQuickRow`). |
| P14 | **Files and snapshots.** | `CallControlsSettingsView.swift` (1,880 lines) and `SnapshotRunner.swift` (2,176) break the under-1,000-line rule. Module snapshots only show the first screen. |

---

## 4. Phase 0: shared building blocks

Do these first, in one session, in the order listed. Each one fixes a problem at its owner (the container, a shared component, or `PermissionsManager`), so pages don't need one-off patches.

### S12 · Snapshot and test setup (first, so every later step has before/after images)
- Split `Core/SnapshotRunner.swift` into `SnapshotRunner+<Feature>.swift` files, each under 1,000 lines.
- For each page: one **first-screen** snapshot at 940×820 pt (the acceptance image), **one per tab**, and a **full-height** image for single-column pages (scroll with `scrollMainScrollView(in:by:)` or render at content height).
- Add a template `SelfTestRunner+<Feature>SettingsLayout.swift`, copied from the Clipboard and Window Snapper layout suites.
- **Pre-register every page** so page work never edits shared files: create a stub layout suite file per page (Scroll Direction, Keyboard Lock, Dock, Screen OCR, Keep Awake, Finder Enhancer, Window Switcher, Custom Commands, Port Killer, Image Studio, Quick Screenshot, Call Controls, Hyper Key) and add each to the central `suites` list in `SelfTestRunner.swift`. Each page also gets its own `SnapshotRunner+<Feature>.swift` that the main runner already calls.

### S6 · Tab scaffold (fixes P13)
- `protocol ToolboxSettingsTab: CaseIterable, Identifiable, Hashable` with `title`, `symbolName` and `static func tab(focusing: ModuleFocusAnchor) -> Self?`.
- `ToolboxSettingsTabBar<Tab>`: the `ViewThatFits` bar both finished pages use.
- `ToolboxTabbedSettingsPage`: holds the selected tab and handles `navState.pendingModuleFocus` in one place (open the tab, expand the disclosure that holds the anchor, scroll, flash).
- Move Clipboard and Window Snapper onto it. **Their snapshots must not change.** Keep the `initialTab:` / `showFineTuning:` init parameters that `SnapshotRunner` uses, and give every new tabbed page the same two parameters.

### S7 · Form helpers (fixes P7)
- `ToolboxSwitch(_ label: String, isOn:)`: the label is required, hidden on screen and used as the accessibility label. It replaces bare `Toggle("", isOn:)`, which gives VoiceOver no name on most pages today, and the two `settingsSwitch` copies.
- `ToolboxNumberField`: commits on Return or blur and clamps to a range (from Clipboard's `numberRow` / `commitNumber`).
- `ToolboxChipPicker`: preset chips plus an optional "Custom" chip that reveals a `ToolboxNumberField` with a unit.

### S4 · `ToolboxCardQuickRow` (fixes P13)
- Pull the shared look out of Clipboard's `autoPasteQuickRow` and Window Snapper's `displayConnectQuickRow`: label, one-line status (tone: normal, muted, or permission), trailing control.
- Lives in `UI/SettingsOverviewCards.swift` next to `ToolboxFeatureCard`. Move both pages onto it; snapshots unchanged.

### S2 · Calm notices (fixes P2, P12)
- **Paused:** the container shows a neutral notice in the `ToolboxOffNotice` style: "Toolbox is paused" / "Features won't run until you resume." / secondary **Resume**.
- **Runtime errors:** the container shows one neutral error notice (red warning icon, one line) and the three orange cards go away (`DockMinimizeSettingsView.swift:34`, `FinderEnhancerSettingsView.swift:52`, `WindowSwitcherSettingsView.swift:41`).
  - **It needs its own observation path.** `ModuleDetailContainerView` holds `let module: any ToolboxModule` and never observes the module; it only observes `ConfigManager`, `PermissionsManager`, `ModuleRegistry`, `navState` and the About state. `lastError` is `@Published` on the three modules, and `DockMinimizeModule` never calls `ModuleRegistry.shared.notifyChanged()` when it sets it (lines 272, 304, 315). So add `var lastErrorPublisher: AnyPublisher<String?, Never>? { get }` to `ToolboxModule` (default `nil`; the three modules return `$lastError.eraseToAnyPublisher()`), and render a small `ModuleErrorNotice` view that subscribes with `.onReceive` into `@State`.
  - Keep today's `permissions.isAccessibilityGranted` guard, so Dock's "Waiting for Accessibility permission." doesn't show next to the permission banner.
  - Self-test: a value sent on the publisher reaches the notice's state; the guard hides it while Accessibility is missing.

### S3 · `ToolboxShortcutRow` (fixes P3, G9)
- One component for "a shortcut on a feature page": title, optional one-line subtitle, recorder (compact, see S9), optional `isOn` binding, `.id(ModuleFocusAnchor.shortcuts)` with the highlight flash, and the Hyper Key tip slot (S8).
- `isOn` is for on-demand tools where `enabled` means "shortcut is on": Screen OCR, Port Killer, Quick Screenshot and Image Studio.
- An inline variant goes inside launch cards as a quick row (built on S4).
- Retire `FeatureToggleShortcutCard`. Dock, Keep Awake and Scroll Direction get a plain "Shortcut" section after their main settings.

### S8 · One Hyper Key tip, dismissible (fixes P4)
- **Change it at its owner:** `HyperKeyHintStrip` itself becomes the short, dismissible tip: one line, "Tip: Caps Lock can press ⌃ ⌥ ⌘ for you." + **Set Up** + ✕. Every call site gets the new behavior at once, including Clipboard (`ClipboardSettingsView.swift:148`) and Window Snapper (`WindowSnapperSettingsView+Shortcuts.swift:91`), which keep their custom `message:` text.
- Placement on upgraded pages: only inside the **first** `ToolboxShortcutRow`. Custom Commands has no `ToolboxShortcutRow` (only compact recorders in rows), so it keeps one tip under the commands list, as today.
- New `general.hyperKeyTipDismissed: Bool = false`, read with `decodeIfPresent` so older configs load unchanged. **This is the only config change in the plan.**
- **Don't restart modules when it changes.** `ConfigManager.runtimeBehaviorEquals` (`ConfigManager.swift:94–102`) ignores only `showModuleCardDetails` and `textSize`; any other change makes `ToolboxApp.swift:57–63` call `applyGeneralPreferences` and `registry.reloadAll`, restarting every module. Add `hyperKeyTipDismissed` to the ignored fields, with a self-test that two configs differing only in this flag compare equal.
- As today, the tip stays hidden while Hyper Key is on.

### S9 · Compact recorders in repeated rows (fixes P5)
- Use `prefersCompactLayout: true` wherever a recorder repeats in a list or card: Custom Commands rows and Call Controls app cards. Window Snapper's keyboard, zone and profile rows already do this.
- `ToolboxShortcutRow` (S3) also uses the compact layout, so feature pages show compact recorders everywhere. The full Basic / Advanced / Key header stays in the Keyboard Shortcuts hub (decision 2).

### S1 · Permissions owned by the module, shown by the container (fixes P1)
- Add `func permissionNeeds(in config: ToolboxConfig) -> [ModulePermissionNeed]` to `ToolboxModule`. The default returns one required Accessibility need (with `accessibilityReason`) when `requiresAccessibility` is true, so modules that don't override behave as today.
- `struct ModulePermissionNeed { kind: .accessibility | .screenRecording | .inputMonitoring; importance: .required | .optional; reason: String }`, where `reason` is one line.
- **Grant, reset and "waiting" stay with each module.** The shared banner must not flatten them into "open System Settings":
  - Screen OCR and Quick Screenshot `requestScreenAccess()` run the quit-and-reopen flow, write the pending toast keys read at `ToolboxApp.swift:87–92`, and keep `isAwaitingScreenPermission`.
  - Window Switcher has its own waiting state and must never prompt unexpectedly.
  - Hyper Key has separate alert and reset flows for Accessibility and Input Monitoring.
  - So `ToolboxModule` also gets `func requestPermission(_ kind:)`, `func resetPermission(_ kind:)` and `func permissionAwaitingPublisher(_ kind:) -> AnyPublisher<Bool, Never>?`. The defaults call `PermissionsManager` (today's Accessibility / Input Monitoring flows). The modules above override them with their existing methods. The banner calls these and subscribes to the waiting publisher (same pattern as S2).
- **One source of truth for Screen Recording:** `PermissionsManager` gets `@Published isScreenRecordingGranted` (refreshed like Input Monitoring) and `simulatedScreenRecordingGranted` for tests. The modules' `screenRecordingGranted` become computed properties that forward to it, so existing readers keep compiling: `ToolboxApp.swift:89`, `SnapshotRunner.swift:61–63`, the guards inside `ScreenOCRModule.swift` (around 328, 716, 733) and `QuickScreenshotModule.swift` (around 164, 575), and Window Snapper's proxy use of `screenOCR.screenRecordingGranted`. `refreshScreenPermission()` / `probeLiveScreenPermission()` become thin calls into the manager.
- New `ModulePermissionBanner(module:)` view. The container uses it, and so does the Keyboard Shortcuts hub, because Hyper Key is not shown in the container.
  - **Required and missing:** today's orange banner, shortened to "Allow Accessibility" + one-line reason + **Grant Access…** + **Open Settings**. "Reset Permission" moves behind a "Not working?" link.
  - **Optional and missing:** one slim line under the header: orange shield icon, "Live thumbnails need Screen Recording.", secondary **Allow…**.
- **Status badge:** orange only when a **required** need is missing, never for optional ones. It comes from `permissionNeeds`; remove the type-casts at `ModuleDetailViews.swift:39–44`.
- **Modules that override the default:**

  | Module | Need | Importance | Notes |
  |---|---|---|---|
  | Screen OCR | Screen Recording | required | only while `screenOCR.enabled` or on capture, as today |
  | Quick Screenshot | Screen Recording | required | same |
  | Window Switcher | Screen Recording | optional | live thumbnails; only while `showThumbnails` is on |
  | Window Snapper | Screen Recording | optional | top-edge window previews; replaces the inline "Allow…" at `WindowSnapperSettingsView+TopEdgeAndZones.swift:150–165` |
  | Call Controls | Accessibility | **optional** | `requiresAccessibility` is `false` today; mute relays and typing auto-mute need it, while hardware mute, camera status and audio switching don't |
  | Hyper Key | Accessibility + Input Monitoring | required | both flows keep their own alert / reset |

- Delete the per-page permission UI listed in P1 and the Window Snapper inline button.
- Self-tests: needs per module (including Call Controls optional and Window Snapper optional), banner choice for required vs optional, badge color ignores optional needs, Screen Recording forwarding (simulated grant visible through the module properties).

### S5 · `ToolboxAppListEditor` and `ToolboxAppPickerMenu` (fixes P6)
- **Picker menu:** Running Apps ▸ · Installed Apps ▸ · Choose Application in Finder… · Enter Bundle ID…, taken from the menu in `WindowSnapperSettingsComponents.swift` (around lines 300–380).
- **List editor:** rows with icon, name, bundle ID and a remove button (with accessibility label); a one-line empty state; optional "Reset to defaults"; an optional collapsed mode (`ToolboxDisclosureCard` with the count in the title).
- Replaces the Dock, Window Switcher and Finder auto-quit lists. The picker menu is also used for Custom Commands "Choose App…", Call Controls "Add Call App…" and the Window Snapper profile editor.
- Self-tests: add, remove, de-duplicate and normalize bundle IDs, each on a fresh binding.

### S10 · Replacing native controls (fixes P7, P8)

| Today | Replace with |
|---|---|
| `Picker` with `.segmented` style | `ToolboxSegmentedControl` (2–4 options) or chips (5 or more) |
| `Picker` as a menu | `ToolboxDropdownMenu` (`UI/ToolboxControls.swift`) |
| `Slider` | `ToolboxChipPicker` with presets and Custom |
| `Stepper` | `ToolboxNumberField` or `ToolboxChipPicker` |
| `.toggleStyle(.checkbox)` | `ToolboxSwitch` |
| `.buttonStyle(.bordered)` | `.toolboxSecondary()` |
| native `Menu("…")` | `ToolboxMenuButton` / `ToolboxIconMenuButton` |
| `DisclosureGroup`, inline "Advanced" rows | `ToolboxDisclosureCard` |
| `SelectableOptionCard` grid for one setting | segmented control or chips; keep compact cards only where a picture helps |

Check a page with:

```bash
grep -nE '(^|[^A-Za-z])(Picker|Slider|Stepper)\(|toggleStyle\(\.checkbox\)|buttonStyle\(\.bordered\)|DisclosureGroup|Toggle\("",' Sources/Toolbox/Modules/<Feature>/*SettingsView*.swift
```

The `(^|[^A-Za-z])` prefix keeps `ToolboxChipPicker(` and similar shared parts from matching.

### S11 · Write the rules down (after Phase 1) ✅ done
- Add short "Feature page layout" bullets (G1–G12) to `AGENTS.md` → *UI & UX Conventions*, and to item 6 of the shared checklist in `docs/feature-roadmap.md` §3.

**Phase 0 is done when:**
- After S12, S6, S7 and S4, Clipboard and Window Snapper snapshots are unchanged (these four steps are pure refactors).
- After S2, S8 and S1, the only differences on those two pages are the expected ones: the neutral paused notice, the new Hyper Key tip, and (Window Snapper) the top-edge Screen Recording line moving to the container.
- Paused, permission and error notices come only from the container (and `ModulePermissionBanner` in the hub).
- The full `--self-test` passes.

---

## 5. Page plans

Each page section has: **Today**, a **target layout** sketch, a **setting map** (every config field and its new home), the main **copy** changes, **tests and snapshots**, and **risk**. Wording in the sketches is a draft; sentence case and no em dashes throughout.

### 5.1 Scroll Direction (S, single column)

**Today:** a prominent toggle-shortcut card comes first, then two large device cards with two-line subtitles, then an interactive test pad that is always open.

```
DEVICE TO FLIP
  [ Mouse wheel ]  [ Trackpad ]                compact cards, no badges
  Flips only this device. The other one follows System Settings.
SHORTCUT
  Turn on or off                [ key caps ]
▸ Test your mouse and trackpad                 collapsed; today's test pad
```

| Setting | Today | New home |
|---|---|---|
| `scrollDirection.enabled` | header switch | header switch (unchanged) |
| `scrollDirection.target` | two large cards | two compact cards + one caption |
| `scrollDirection.shortcut` | `FeatureToggleShortcutCard`, first on the page | Shortcut section (`ToolboxShortcutRow`) |
| test pad (live) | always open | "Test your mouse and trackpad" disclosure |

**Copy:** "Mouse Wheel" → "Mouse wheel", subtitle → "Classic wheels. The trackpad stays as is." · Trackpad subtitle → "Trackpad gestures and smooth mice like Magic Mouse." · The 18-word section subtitle becomes the caption above.
**Tests:** `ScrollDirectionSettingsLayout` (caption for each target, `.shortcuts` anchor present). Snapshots: first screen, and test pad open.
**Risk:** low. Check that scrolling inside the open test pad doesn't scroll the page.

### 5.2 Keyboard Lock (S, single column)

**Today:** already close to the rules: one red prominent button that is disabled with a tooltip when paused or missing Accessibility, plus duration chips. Below that sit a mouse switch and three info cards under "How Release Works".

```
LOCK
  Ready to clean                            [ Lock for 1 min ]   red prominent, as today
  Unlocks after   [10s] [30s] [1m] [2m] [5m]
  Also lock mouse and trackpad                        ( on )
  Unlocks by itself when the timer ends.               one visible safety line
▸ Other ways to unlock                                 today's three safety cards as three short lines
```

| Setting | Today | New home |
|---|---|---|
| `cleanLock.durationSeconds` | chips | chips (unchanged), row title "Unlocks after" |
| `cleanLock.lockMouseAndTrackpad` | switch "Also lock mouse & trackpad clicks" | switch "Also lock mouse and trackpad" |
| Lock button | red prominent | unchanged (the page's one prominent button) |
| safety info | three `InfoFeatureCard`s | one visible line + "Other ways to unlock" disclosure (countdown, 3-second hold, Touch ID / Lock Screen / quitting Toolbox) |

**Tests:** disabled reasons and tooltips (paused, no Accessibility). Snapshot.
**Risk:** low. The safety line must stay visible: people need to trust they can't get locked out.

### 5.3 Dock Click to Minimize (S, single column)

**Today:** orange error card; prominent toggle-shortcut card first; four large action cards with badges; "Trigger & Modifiers" (segmented control + switch); its own excluded-apps editor (about 170 lines).

```
WHEN YOU CLICK THE ACTIVE APP'S DOCK ICON
  [ Hide ] [ Send behind ] [ Minimize all ] [ Minimize front ]    compact cards
  <DockActionMode.explanation for the selected mode>              one caption
  Click         [ Single click | Double click ]
EXCLUDED APPS (2)                                                 ToolboxAppListEditor, collapsed
SHORTCUT
  Turn on or off                [ key caps ]
▸ Fine-tuning:  Hold ⌘ ⌥ ⌃ ⇧ for the normal Dock click            ( on )
```

| Setting | Today | New home |
|---|---|---|
| `dockMinimize.enabled` | header | header |
| `actionMode` | four big cards with badges | four compact cards + caption from `DockActionMode.explanation` |
| `clickMode` | "Trigger & Modifiers" segmented | "Click" segmented, under the cards |
| `ignoreModifiedClicks` | switch | Fine-tuning |
| `excludedBundleIDs` | custom editor | `ToolboxAppListEditor`, collapsed, count in the title |
| `shortcut` | `FeatureToggleShortcutCard` | Shortcut section |
| `lastError` | orange card | container error notice (S2) |

**Copy:** card titles "Hide", "Send behind", "Minimize all", "Minimize front"; the caption carries "click again to bring it back".
**Tests:** `DockSettingsLayout` (titles and captions per mode, excluded-apps count summary). Snapshot.
**Risk:** low. The shared editor must keep today's bundle-ID normalization.

### 5.4 Screen OCR (S, single column)

**Today:** "Capture" section with a Capture Now row, a shortcut row (recorder plus a switch bound to `screenOCR.enabled`; there is no header switch), the Hyper Key tip and a Screen Recording row with an orange badge and buttons. Then three recognition switches and a full list of this session's captures.

```
[ container: "Allow Screen Recording" when missing ]
CAPTURE
  ┌ Drag over text or a QR code to copy it. Runs on your Mac.   [ Capture Now ]   secondary
  └ Shortcut  [ ⌃⌥⌘0 ]                                           ( on )           quick row
READING
  Keep line breaks                                               ( on )
  Read QR codes and barcodes                                     ( on )
RECENT · this session only
  last 3 captures · Show all (12) · Clear
▸ Fine-tuning:  Show a confirmation toast
```

"Capture Now" is secondary, matching Clipboard's "Open Dropdown". It stays visible but disabled, with a tooltip, while Screen Recording is missing.

| Setting | Today | New home |
|---|---|---|
| `screenOCR.enabled` (shortcut on) | switch in shortcut row | quick-row switch in the capture card |
| `screenOCR.shortcut` | recorder row | quick-row recorder (`.shortcuts` anchor) |
| `preserveLineBreaks` | switch | Reading |
| `detectQRCodes` | switch | Reading |
| `showToast` | switch | Fine-tuning |
| Screen Recording | page row, orange badge + 2 buttons | container banner (S1) |
| recent captures | full list | last 3 + "Show all" + Clear |

**Tests:** recent-list truncation, shortcut summary. Snapshots with and without permission (simulated).
**Risk:** low once S1 lands.

### 5.5 Keep Awake (M, single column)

**Today:** five sections, 166 words of subtitles (the longest, 37 words, explains the header switch). The toggle-shortcut card comes first; then "Persistent Keep Awake" chips; "Temp Timer" with a custom orange start/stop button, chips and live stats; three strategy cards; "Defaults"; "Display Sleep & Timing" with two steppers.

**Behavior to keep:** the header switch is `persistentEnabled` (stay awake for N minutes after every wake). The shortcut starts and stops the temp timer (`module.toggle()`). The temp timer ends after N minutes **without activity**.

```
RIGHT NOW
  ┌ Sleeping normally                                     [ Keep Awake ]   the one prominent button
  │   (while on: "Awake · ends after 1 h idle"            [ Allow Sleep ])
  │ Ends after   [15m] [30m] [1h] [2h] [4h] [Never]
  └ (only while on)  Next nudge 2:10 · Idle 12 s · 4 nudges
AFTER EVERY WAKE                       turned on with the switch at the top of this page
  Stay awake for   [15m] [30m] [1h] [2h] [4h] [Never]
HOW
  Method   [ Automatic | Mouse nudge | Power assertion ]   one caption for the selected
  Keep the screen on                                    ( on )
SHORTCUT
  Start or stop the timer        [ key caps ]
▸ Fine-tuning
  Start when Toolbox opens · Display sleep: 10 min (detected) [Refresh]
  Nudge before sleep [10s][20s][30s][60s][Custom] · Backup nudge every [1m][2m][4m][8m][Custom]
  (both nudge rows disabled, with a tooltip, for Power assertion)
```

| Setting | Today | New home |
|---|---|---|
| `persistentEnabled` | header switch | header switch (unchanged) + one-line note in "After every wake" |
| `persistentDurationMinutes` | chips | "After every wake" chips |
| `defaultDurationMinutes` | "Temp duration" chips | "Right now" chips ("Ends after") |
| start / stop temp timer | custom orange button | the page's prominent button, in a neutral (non-orange) tint; chips on this page use the same tint. The module's brand color (`KeepAwakeModule.accentColor`, used by the header, sidebar and Dashboard) stays orange (decision 5) |
| live stats | labels in the timer section | one line inside the card, only while on |
| `strategy` | three cards | segmented: Automatic (`both`), Mouse nudge (`smartMouseJiggle`), Power assertion (`powerAssertion`) |
| `preventDisplaySleep` | Defaults switch | "How" switch |
| `activeOnLaunch` | Defaults switch | Fine-tuning |
| detected display sleep + Refresh | own section | Fine-tuning row |
| `jiggleLeadSeconds` (5–300) | stepper | Fine-tuning chips + Custom |
| `fallbackJiggleIntervalSeconds` (15–600) | stepper | Fine-tuning chips + Custom |
| `shortcut` | `FeatureToggleShortcutCard` | Shortcut section |

**Copy:** "Temp Timer" → "Right now" · "Persistent Keep Awake" → "After every wake" · "Activate when Toolbox launches" → "Start when Toolbox opens" · "Also prevent display sleep" → "Keep the screen on" · Method captions: Automatic "Holds the Mac awake and nudges the cursor if needed." / Mouse nudge "Moves the cursor 1 px just before the screen sleeps." / Power assertion "Holds the Mac awake without moving the cursor."
**Tests:** method captions, persistent-state summary, disabled nudge rows. Snapshots idle and active (simulate a temp session).
**Risk:** medium. The card must show the right state while a *persistent* session runs (two session kinds); keep today's `module.toggle()` call and label logic.

### 5.6 Finder Enhancer (M, tabs General · Auto-Quit)

**Today:** orange error card; "Cut & Paste" (2 switches); "Finder Shortcuts" (Return, F2, mouse buttons, plus inline "Advanced" button-number steppers); "Auto-Quit" (switch, mode, delay slider, list editor with Reset Defaults, protected-apps note). 10 rows, 165 subtitle words.

**General**
```
IN FINDER
  Cut and paste files with ⌘X and ⌘V                     ( on )
  Return opens the selection                              ( off )
  F2 renames                                              ( off )
  Mouse back and forward buttons                          ( off )
APPS
  ┌ Quit apps when their last window closes              ( off )
  └ Only listed apps · 0.5 s wait                          Customize ›
▸ Fine-tuning:  Show a toast after ⌘X · Mouse buttons: back [3] forward [4]
```
**Auto-Quit**
```
[ OffNotice when auto-quit is off: "Auto-quit is off" · Turn On ]
WHICH APPS     [ Only these apps | All apps except these ]
  ToolboxAppListEditor for the current mode · Reset to defaults
WAIT           [0.2s] [0.5s] [1s] [2s] [Custom]
  Apps with unsaved work still ask first. Minimized and full-screen windows keep an app open.
```

| Setting | Today | New home |
|---|---|---|
| `enabled` | header | header |
| `enableCutAndPaste` | switch | General |
| `showCutToast` | switch | Fine-tuning |
| `enableReturnToOpen` | switch | General |
| `enableF2ToRename` | switch | General |
| `enableMouseBackForward` | switch | General |
| `mouseBackButtonNumber` / `mouseForwardButtonNumber` | inline "Advanced" steppers | Fine-tuning number fields |
| `enableAutoQuitOnLastWindowClose` | switch | General card switch + Off notice on the tab |
| `autoQuitMode` | segmented | Auto-Quit tab segmented |
| `autoQuitDelayMs` (200–2000) | slider | chips + Custom |
| `autoQuitAllowlistBundleIDs` / `autoQuitExcludedBundleIDs` | custom editor + Reset Defaults | `ToolboxAppListEditor` showing the list for the current mode + Reset to defaults |
| protected-apps note | paragraph | one line |
| `lastError` | orange card | container error notice |

**Summary:** `FinderEnhancerSettingsSummary.autoQuit` → "Only listed apps · 0.5 s wait" / "All apps except 2 · 1 s wait".
**Tests:** tab order, `tab(focusing:)`, summaries, delay clamping. Snapshots for both tabs.
**Risk:** low to medium. Switching mode must keep both lists.

### 5.7 Window Switcher (M, single column)

**Today:** orange error card; "Shortcut & Trigger" (modifier, current-app shortcut, Hyper Key tip, Preview); "Appearance & Actions" (style, thumbnails, Screen Recording row with orange badge and buttons, quick actions); "Windows Shown" (4 switches); a custom excluded-apps disclosure. 11 rows, 172 words.

```
OPEN IT
  Hold  [ ⌥ Option | ⌃ Control | ⌘ Command ]  + Tab                 [ Preview ]   secondary
  Current app's windows only        [ key caps ]
LOOK
  Style            [ Thumbnail strip | Compact list ]
  Live thumbnails                                     ( on )    missing permission → container's optional line
  Quick keys while open                               ( on )
     W close · M minimize · H hide · Q quit · / filter       one line of key caps
WINDOWS SHOWN                      four independent filters (WindowEnumerator.swift:495–504)
  Minimized windows                ( on )
  Windows of hidden apps           ( on )
  This Space only                  ( off )
  This display only                ( off )
EXCLUDED APPS (0)                  ToolboxAppListEditor, collapsed
```

| Setting | Today | New home |
|---|---|---|
| `enabled` | header | header |
| `triggerModifier` / `triggerKey` | segmented | "Open it" segmented + Tab key cap |
| `currentAppOnlyShortcut` | recorder row + Hyper Key tip | `ToolboxShortcutRow` (tip via S8) |
| Preview | bordered button row | secondary button in "Open it" |
| `layoutStyle` | segmented | "Look" segmented |
| `showThumbnails` | switch + Screen Recording row | switch; permission via container (S1, optional) |
| `enableQuickActions` | switch with a 24-word subtitle | switch + key-cap line |
| `includeMinimized`, `includeHiddenApps` | switches | switches (independent of the other filters; no disabled states) |
| `activeSpaceOnly`, `activeDisplayOnly` | switches | switches |
| `excludedBundleIDs` | custom disclosure | `ToolboxAppListEditor`, collapsed with count |
| `lastError` | orange card | container error notice |

**Tests:** key-cap line, filter switches bound to the right fields. Snapshot.
**Manual:** "This display only" needs a second display, so check it on the multi-display work Mac.
**Risk:** low.

### 5.8 Custom Commands (M, single column list)

**Today:** command rows already expand inline to edit ("Click a command to edit", "N of M enabled", empty-state text). Problems: each row has a full-height recorder (Basic / Advanced / Key header); "Add Command" opens a builder with a native Templates menu; the Hyper Key tip sits under the list; "Last Run Output" is always visible; "Menu Bar" is a whole section.

```
COMMANDS                                         3 of 4 on        [ + Add ▾ ]   Blank · templates
  Build project     Shell · make build             [ ⌃⌥⌘B ]   ( on )   ›
  Open Jira         Link · jira.example.com        [ ⌃⌥⌘J ]   ( on )   ›
  (an open row is today's editor: compact recorder, kind segmented, Test, Duplicate, Delete, Done)
  Empty state: "No commands yet."  [ Add Command ]
▸ Last output · "Build project · 2 min ago"        collapsed; Copy / Clear inside
▸ Fine-tuning:  Show in the menu bar (up to 4)
```

| Setting | Today | New home |
|---|---|---|
| `customCommands.enabled` | header | header |
| per command `name` / `kind` / `payload` / `showNotification` | inline editor | inline editor (same fields; `ToolboxSegmentedControl` for kind; shared app picker for Open App) |
| per command `shortcut` | full recorder in the row | compact key caps in the row (S9) |
| per command `enabled` | switch | `ToolboxSwitch` labelled with the command name |
| Add / Templates / Test | bordered buttons + native Menu | "+ Add ▾" menu (Blank + templates); Test stays in the editor |
| last run output | always-visible section | collapsed disclosure, status in the summary |
| `general.showQuickCommandsInMenuBar` | "Menu Bar" section | Fine-tuning |

**Tests:** row detail text per kind (`CustomCommandsSettingsSummary.rowDetail`), template insertion, last-output summary. Snapshots: list, open row, empty state.
**Risk:** medium. The conflict check added in `24bf199` (new commands vs. existing) must behave the same: keep the same recorder options (`editsDraft`, `checksConflicts`).

### 5.9 Port Killer (M, tabs General · Ports)

**Today:** "Default action" as two big cards; "Popover & Scanning" (Open Popover, shortcut row with a switch bound to `enabled`, Hyper Key tip, refresh interval, hide-system switch, two popover-size steppers); a favorite-ports editor; a live list of listening ports with filters, Stop / Force Kill and a context menu. Polling runs while the page is open.

**General**
```
OPEN PORT KILLER
  ┌ See what's listening and stop it.                  [ Open Port Killer ]   secondary
  └ Shortcut [ ⌃⌥⌘P ]                                   ( on )
CLICKING A PORT
  [ Graceful stop | Force kill ]     one caption
  ┌ Favorite ports: 3000 · 5173 · 8000 · 8080            Customize ›   opens Ports
▸ Fine-tuning:  Hide macOS system processes · Refresh every [2s][5s][10s] · Popover size [S][M][L][Custom]
```
**Ports**
```
FAVORITES        [3000 ×] [5173 ×] [8000 ×] [8080 ×]  [ + Add Port ]    "Favorites sort to the top."
LISTENING NOW    search, filters, rows with Stop / Force Kill, context menu (copy port or PID, reveal folder)
                 refreshes only while this tab is showing
```

| Setting | Today | New home |
|---|---|---|
| `enabled` (shortcut on) | switch in shortcut row | quick-row switch |
| `shortcut` | recorder row | quick-row recorder |
| open popover | bordered button row | secondary button in the card |
| `defaultSignal` | two big cards | segmented + caption |
| `favoritePorts` | editor section | Ports tab chips + summary card on General |
| live port list | page section | Ports tab (decision 3) |
| `refreshIntervalSeconds` | segmented | Fine-tuning chips |
| `hideSystemProcesses` | switch | Fine-tuning |
| `popoverWidth` / `popoverHeight` | two steppers | Fine-tuning size presets + Custom (same pattern as `ClipboardDropdownSizePreset`) |

**Polling:** call `setSettingsVisible(true)` only while the Ports tab is showing, instead of for the whole page.
**Tests:** tab order and focus, size-preset mapping, the polling flag following the tab. Snapshots for both tabs.
**Risk:** medium (polling lifecycle).

### 5.10 Image Studio (L, tabs General · Output · Saving)

**Today:** five sections, 17 rows, 237 words. Launch row, shortcut row (switch bound to `enabled`) and Hyper Key tip. "Output defaults" has a format menu with a 30-word subtitle, a quality slider, a sizing menu with three dependent menus and two checkboxes. "Privacy" has two switches and a JPEG background segmented picker. "Saving" has the save-behavior menu, suffix, folder, trash backup, toast and close-after-export. "Batch" has a stepper and a subfolders switch.

**General**
```
OPEN IMAGE STUDIO
  ┌ Compress, resize, and convert images. No permissions needed.   [ Open Image Studio ]   secondary
  └ Shortcut [ key caps ]                                            ( on )
DEFAULTS FOR NEW BATCHES
  ┌ Output    JPEG · 78% · longest side 2048 px                       Customize ›
  ┌ Privacy   Remove location and camera info                ( on )
  │           quick row: Keep title and copyright            ( off )   disabled while the switch above is off
  ┌ Saving    Next to the original, adds "-compressed"                Customize ›
▸ Fine-tuning:  Batch limit [25][50][100][Custom] · Include subfolders when dropping a folder
```
**Output**
```
FORMAT     [ Keep original | JPEG | PNG | HEIC | AVIF ]     one caption for the selected format
QUALITY    [60%] [78%] [90%] [100%] [Custom]                disabled, with a tooltip, for PNG
SIZE       [ Original | Longest side | Scale | Exact size | File size ]
           shows only the control for the selected mode:
           Longest side → pixel chips · Scale → % chips · File size → size chips
           Exact size → W × H fields · Keep aspect ratio (switch) · Allow enlarging (switch)
JPEG BACKGROUND   [ White | Black ]   "Fills transparent areas."   disabled when it can't apply
```
**Saving**
```
WHERE      [ Next to original | Clipboard | Folder | Replace original ]
  Name suffix      [ -compressed ]          Next to original, Folder
  Folder           ~/Desktop  [ Choose… ]   Folder
  Move originals to Trash first   ( on )    Replace original
  (rows that don't apply stay visible but disabled, with a tooltip)
AFTER EXPORT
  Show how much space was saved   ( on )
  Close Image Studio when done    ( on )
```

| Setting | Today | New home |
|---|---|---|
| `enabled` (shortcut on), `shortcut` | shortcut row | launch-card quick row |
| `defaultOutputFormat` | menu `Picker` | Output: format chips + caption; General: Output card summary |
| `compressionQuality` (0.10–1.0) | slider | Output: chips + Custom |
| `sizingMode` | menu `Picker` | Output: segmented |
| `maxDimensionPixels`, `resizePercent`, `targetSizeBytes` | menu `Picker`s | Output: chips for the selected mode |
| `exactWidthPixels`, `exactHeightPixels` | fields | Output: W × H fields |
| `exactMaintainAspect`, `allowUpscale` | checkboxes | Output: switches |
| `jpegAlphaBackground` | segmented `Picker` | Output: segmented |
| `stripMetadata` | switch | General: Privacy card switch |
| `keepIPTCCopyright` | switch | General: Privacy card quick row |
| `saveBehavior` | menu `Picker` | Saving: segmented; General: Saving card summary |
| `filenameSuffix`, `defaultSaveDirectory`, `trashBackupOnOverwrite` | rows | Saving, each disabled when it doesn't apply |
| `showToast`, `closeAfterApply` | switches | Saving: "After export" |
| `maxBatchItems` (5–100) | stepper | Fine-tuning chips + Custom |
| `recursiveFolderDrop` | switch | Fine-tuning |

**Summary:** `ImageStudioSettingsSummary.output` / `.saving`.
**Tests:** tab order and focus; summaries for every sizing mode and save behavior; disabled rules (quality for PNG; suffix, folder and trash by save behavior). Snapshots: three tabs, plus Output in Exact size mode.
**Risk:** medium. Many dependent controls; keep the existing clamping helpers (for example `clampedTargetSizeBytes`).

### 5.11 Quick Screenshot (L, tabs General · Editor · Saving)

**Today:** three sections, 20 rows, 253 words. "Capture" holds Capture Now, the shortcut row (switch bound to `enabled`), Hyper Key tip, Screen Recording row, open editor after capture, close after copy, and omit window shadow. "Quick Editor" holds remember-last-tool, starting tool, redaction mode (a 30-word-plus subtitle), strength, box color, shape color and stroke, highlighter color and mode, text background, beautify, and Reset to Defaults. "Saving" holds format, JPEG quality slider, folder and toast.

**General**
```
[ container: "Allow Screen Recording" when missing ]
CAPTURE
  ┌ Capture an area or a window.                        [ Capture Now ]   secondary
  └ Shortcut [ key caps ]                                ( on )
AFTER CAPTURE   [ Open the editor | Copy to clipboard ]
  Close the editor after copying                         ( on )   disabled for "Copy to clipboard"
  ┌ Editor    Starts with Arrow · Pixelate · Beautify off           Customize ›
  ┌ Saving    PNG · Desktop                                          Customize ›
▸ Fine-tuning:  Leave out the window shadow · Show a confirmation toast
```
**Editor**
```
START
  First tool              [ Arrow ▾ ]      ToolboxDropdownMenu: Last used, Select, Arrow, …
  Remember tool settings                    ( on )
REDACT
  Style       [ Pixelate | Blur | Solid box | Smart erase ]     one caption
  Strength    [ Light | Medium | Strong ]
  Box color   [ Black | White | Slate ]     only for Solid box (disabled otherwise)
DRAWING
  Shapes        color swatches + stroke
  Highlighter   color + [ Freehand | Box ]
  Text          [ Filled | Pill | Plain ]
BEAUTIFY
  Frame screenshots                         ( off )
  Backdrop      swatches: None, Midnight, Sunset, Emerald, Graphite, macOS, Light
[ Reset Editor Defaults ]   secondary; disabled when nothing has changed
```
**Saving**
```
FORMAT    [ PNG | JPEG ]
  JPEG quality   [70%] [80%] [90%] [100%] [Custom]    disabled for PNG
FOLDER    ~/Desktop   [ Choose… ]    "Used by ⌘S."
```

| Setting | Today | New home |
|---|---|---|
| `enabled` (shortcut on), `shortcut` | shortcut row | capture-card quick row |
| `openEditorAfterCapture` | switch | General: "After capture" segmented |
| `closeEditorAfterCopy` | switch | General, disabled for "Copy to clipboard" |
| `omitWindowShadow` | switch (35-word subtitle) | Fine-tuning |
| `showToast` | switch | Fine-tuning |
| `defaultTool` | menu `Picker` | Editor: dropdown |
| `rememberLastToolSettings` | switch | Editor |
| `defaultRedactMode` | segmented `Picker` | Editor: segmented + caption |
| `toolPresets.redact.strength` / `.solidColor` | segmented `Picker`s | Editor segmented (box color only for Solid box) |
| `toolPresets` arrow / rectangle / ellipse color and stroke | shapes row | Editor: Shapes |
| `toolPresets.highlighter` color / mode | row | Editor: Highlighter |
| `toolPresets.text.backgroundStyle` | segmented `Picker` | Editor: Text |
| `toolPresets.beautify` enabled / backdrop | row | Editor: Beautify |
| Reset to Defaults | bordered button | Editor: secondary, disabled when unchanged |
| `saveFormat` | segmented `Picker` | Saving: segmented |
| `jpegQuality` (0.1–1.0) | slider | Saving: chips + Custom |
| `defaultSaveDirectory` | row | Saving |
| not on the page today (unchanged) | n/a | `lastUsedTool`, per-tool dash / fill / corner, step, crop, beautify padding / radius / shadow stay editor-only |

**Tests:** tab order and focus; summaries; disabled rules (close after copy, JPEG quality, box color); whether Reset is enabled. Snapshots for three tabs.
**Risk:** medium. Keep Reset and the `defaultRedactMode` mirroring logic exactly as they are.

### 5.12 Call Controls (XL, tabs General · Shortcuts · Call Apps · Audio)

**Today:** one view of 1,880 lines: 7 sections, 13 rows, 10 switches, 398 words of subtitles (longest 54). In order: live status (mic card, output card, camera pill, last relayed action), a custom Accessibility banner, mic and video shortcuts with a readiness strip and a hardware-mute switch, the Hyper Key tip, scope as three big cards, call-app cards with recorders plus Reset Presets and an add-app builder (menu scanning, `DisclosureGroup`, focus restore), floating pill and notifications (4 rows + Reset Corner), typing guard with a slider plus the hardware-only shortcut, Bluetooth headphone audio (switch, fallback mic menu, toast, pinned warning, note), and audio devices (cycle shortcut, outputs and inputs with stars).

**General**
```
[ container: "Allow Accessibility" when missing ]
NOW   Mic on · Camera off · AirPods Pro · Last: Zoom mute               [ Mute ]  [ Output ▾ ]
FEATURES
  ┌ Shortcuts       Mute ⌃⌥⌘M · Camera ⌃⌥⌘V · Everywhere          Customize ›
  ┌ Call apps       Zoom, Teams, Slack, Meet · 4 on                 Customize ›
  ┌ Floating pill                                          ( on )
  │   quick row: Only during calls                         ( on )
  ┌ Mute while typing                                      ( off )
  │   quick row: Unmute after [0.25s][0.45s][0.7s][1s][Custom]
  ┌ Headphones in stereo                                   ( off )
  └   Uses your Mac's mic instead of the headset mic         Customize ›   opens Audio
▸ Fine-tuning:  Show camera in the pill · Reset pill position · Show toasts
```
**Shortcuts**
```
YOUR SHORTCUTS
  Mute mic               [ key caps ]   ● Works in Zoom, Teams, Slack, Meet
  Camera on/off          [ key caps ]   ● Works in Zoom, Teams, Meet
  Mac mic only           [ key caps ]   Leaves call apps alone. No Accessibility needed.
  Next favorite output   [ key caps ]
WHERE THEY WORK   [ Everywhere | Open call apps | Focused call app ]    one caption
  Also mute the Mac mic                                  ( off )   "May trigger Slack or Teams warnings."
```
**Call Apps**
```
  ┌ Zoom      Mic [ ⌘⇧A ]   Camera [ ⌘⇧V ]      ( on )   ⋯   window title, focus restore
  ┌ Teams     …
  [ + Add Call App ▾ ]   shared app picker → today's builder (scan menus, manual shortcuts, advanced)
  [ Reset Presets ]      secondary; disabled when presets are unchanged
```
**Audio**
```
HEADPHONES IN STEREO
  [ OffNotice when off: "A Bluetooth headset mic lowers sound quality." · Turn On ]
  Use instead      [ Auto ▾ ]       Auto prefers a USB mic, then the built-in mic
  status line · [ Allow Headset Mic ] when needed
  warning when the chosen mic is missing
  Show a toast when the mic switches                     ( on )
  ▸ Why?           today's long explanation
OUTPUTS   ★ favorites · click to make default
INPUTS    ★ favorites
```

| Setting | Today | New home |
|---|---|---|
| `enabled` | header | header |
| `micShortcut` | "My Mic Keybind" | Shortcuts: "Mute mic" |
| `videoShortcut` | "My Video Keybind" | Shortcuts: "Camera on/off" |
| `osMuteShortcut` | "Hardware-Only Mic Shortcut (Optional)" | Shortcuts: "Mac mic only" |
| `cycleOutputShortcut` | Audio Devices section | Shortcuts: "Next favorite output" |
| `overrideScope` | three big cards | Shortcuts: segmented + caption |
| `syncHardwareMuteWithAppMicToggle` | "Also Mute macOS Hardware Mic" | Shortcuts: "Also mute the Mac mic" |
| readiness strip | under the shortcuts | one readiness line per shortcut |
| `appShortcutMappings[]` (`enabled`, mic / video shortcut, `requiredWindowTitleSubstring`, `allowBriefFocusRestore`) | app cards | Call Apps cards: compact recorders, extra fields behind ⋯ |
| add custom app (scan, manual) | builder | Call Apps tab: same builder, shared app picker |
| Reset Presets | button | Call Apps: disabled when unchanged |
| `showFloatingMicIndicator` | switch + Reset Corner | General card switch; Reset → Fine-tuning |
| `showFloatingPillOnlyDuringCalls` | switch | General card quick row |
| `showVideoInFloatingIndicator` | switch | Fine-tuning |
| `showToasts` | switch | Fine-tuning |
| `autoMuteWhileTyping` | switch | General card |
| `typingUnmuteDelayMs` (250–1000) | slider | General card quick-row chips + Custom |
| `preventBluetoothMicSwitch` | switch | General card + Audio Off notice |
| `bluetoothMicLockFallbackUID` | `Picker` | Audio: `ToolboxDropdownMenu` |
| `showBluetoothMicLockToast` | switch | Audio |
| `favoriteOutputUIDs` / `favoriteInputUIDs` | device lists | Audio lists |
| live status (mic, output, camera, last action) | two cards + pills | General: one-line strip |
| Accessibility banner | custom inline banner | container (S1) |

**Copy:** "Floating Call Status Pill" → "Floating pill" · "Only Show During Active Calls" → "Only during calls" · "Include Video Camera Status in Pill" → "Show camera in the pill" · "Show Toast Notifications" → "Show toasts" · "Auto-Mute Mic While Typing" → "Mute while typing" · "Use my Mac's microphone instead of the headset's" → "Headphones in stereo" · "Microphone to use instead" → "Use instead" · "Call Apps to Override" → "Call apps".
**Files:** split into `CallControlsSettingsView.swift` (shell and tab bar), `+General.swift`, `+Shortcuts.swift`, `+CallApps.swift`, `+AddCallApp.swift` and `+Audio.swift`, each under 1,000 lines. Land the split first with no visual change, then the redesign.
**Tests:** tab order and focus (the `.floatingPill` anchor → General); summaries for the Shortcuts and Call apps cards; scope captions; Reset disabled state. Snapshots for four tabs.
**Manual:** the Bluetooth checks in `docs/testing.md` §5, plus a Zoom or Teams relay smoke test.
**Risk:** high: the largest page, with live audio state and Accessibility relays. Do it last.

### 5.13 Hyper Key section (S, Keyboard Shortcuts hub)

**Today:** a section with the on/off row, its own permission banner with `.bordered` buttons, an external Caps Lock remap warning (`externalCapsLockWarning`, line 49), a System Settings modifier-key hint (line 56), a tap-threshold slider (step 10 ms, default 250 ms), a live key tester (`liveKeyTesterStrip`, line 193), and a link card to Keyboard Shortcuts.

```
CAPS LOCK AS HYPER KEY
  Hold Caps Lock for ⌃ ⌥ ⌘. Tap it for Caps Lock.        ( on )
  [ ModulePermissionBanner when Accessibility or Input Monitoring is missing ]
  [ external remap warning, when present: neutral notice, one line + detail ]
  Tap speed   [ Quick ] [ Normal ] [ Relaxed ] [ Custom ]     Normal = 250 ms; Custom keeps today's range
  Try it      live key tester strip (as today, shown while Hyper Key is on)
  ▸ Not working?    System Settings modifier-key hint, reset permissions, what to check
```

| Setting / element | Today | New home |
|---|---|---|
| `hyperKey.enabled` | switch row | switch row |
| `tapThresholdMs` | slider | chips + Custom (clamped with `HyperKeyConfig.clampedTapThresholdMs`) |
| permission UI | own banner | shared `ModulePermissionBanner` (S1) |
| `externalCapsLockWarning` | warning row | visible neutral notice when present (it explains why Hyper Key misbehaves) |
| System Settings modifier-key hint | always-visible text | "Not working?" disclosure |
| `liveKeyTesterStrip` | visible strip | "Try it" row, visible while Hyper Key is on |
| link to Keyboard Shortcuts | link card | unchanged |

**Risk:** low.

---

## 6. Taglines

Taglines show on Dashboard cards and in each page header, so they should fit on one line. Detail that no longer fits moves into `aboutSummary` (the collapsed "About This Feature"). No em dashes; the existing self-test checks this.

| Module | Today | Proposed |
|---|---|---|
| Dock Click to Minimize | Click an active app in the Dock to make it disappear and click again to bring it back. | Hide the active app with a click on its Dock icon. |
| Screen OCR | Drag-select any area on screen to copy unselectable text or QR codes, completely offline. | Copy text or QR codes from anywhere on screen. |
| Keep Awake | Reads your Mac's display sleep timer and nudges or holds an assertion just in time. | Keep your Mac awake for a while or after every wake. |
| Window Switcher | Switch directly between individual open and minimized windows with keyboard navigation and optional live thumbnails. | Switch between windows, not just apps. |
| Finder Enhancer | Add ⌘ X cut-and-paste, Return-to-open, and mouse back/forward in Finder, plus optional auto-quit when an app's last window closes. | Better Finder keys, plus auto-quit for apps. |
| Quick Screenshot | Capture any area or window into a fast floating editor to annotate, redact secrets, copy to clipboard, or share. | Capture, mark up, and redact screenshots fast. |
| Image Studio | Compress, resize, convert, strip photo metadata, and crop images 100% offline with zero permissions. | Compress, resize, and convert images offline. |
| Port Killer | Inspect active listening TCP ports and kill stuck dev servers in one click. | See which ports are busy and stop stuck servers. |
| Call Controls | Use one custom mic and video shortcut across Teams, Zoom, Slack & Meet, switch audio devices, and auto-mute while typing. | One mute and camera shortcut for every call app. |
| Keyboard Lock | Temporarily disable your keyboard and trackpad on a countdown timer so you can dust or clean your keys without accidental presses. | Lock the keyboard and trackpad while you clean. |
| Scroll Direction, Custom Commands, Clipboard History, Window Snapper, Keyboard Shortcuts & Hyper Key | already short, or done | keep |

Change each tagline in the same commit as its page. Check `aboutSummary` keeps anything the short tagline drops (for example Image Studio's metadata stripping and cropping, Finder Enhancer's mouse buttons, Call Controls' audio switching).

---

## 7. Rollout

| Phase | Work | Why this order |
|---|---|---|
| **0** | S12 → S6, S7, S4 (no visual change) → S2, S3, S8, S9 → S1 → S5 → S10 table | Every page depends on these. The first group is checked by unchanged snapshots of the two finished pages. |
| **1** | Scroll Direction, Keyboard Lock, Dock, Screen OCR; then S11 (rules into `AGENTS.md`) | Small single-column pages prove the shared parts (shortcut row, app list, permission banner) at low risk. |
| **2** | Finder Enhancer, Window Switcher, Keep Awake, Custom Commands, Port Killer | Medium pages; the first new tabbed pages (Finder, Port Killer). |
| **3** | Image Studio, Quick Screenshot, Call Controls | Large pages with many dependent controls. Call Controls last, file split first. |
| **4** | Hyper Key section; delete `FeatureToggleShortcutCard` and the old `HyperKeyHintStrip` uses; remove dead helpers; final copy check; refresh screenshots in `docs/screenshots` if they show old pages | Cleanup once nothing uses the old parts. |

**Parallel work:** after Phase 0, each page touches only its own files. Shared files are `CHANGELOG.md` (one bullet per page) and the self-test suite list (one line per suite); after S12, snapshots are per feature. Up to three pages can run at once, each in its own worktree and branch, merged smallest first.

**Commits:** one commit per page, with its `CHANGELOG.md` bullet under `## [Unreleased]` (added at merge time, see §11), for example "**Dock Click to Minimize**: simpler settings page: click action first, excluded apps folded away, shortcut at the end". Phase 0 changes that users can see (paused notice, permission banner, Hyper Key tip) get their own bullets.

---

## 8. Definition of done (per page)

1. The first-screen snapshot (940×820 pt) shows the main action or settings without scrolling.
2. The setting map covers every config field of the module; nothing is removed.
3. Titles in sentence case, subtitles around 12 words or fewer, no em dashes.
4. At most one prominent button; orange only from the S1 permission UI.
5. The S10 grep finds no native controls left on the page.
6. Every switch is a `ToolboxSwitch` with a label.
7. Deep links land: `.shortcuts`, `.floatingPill` and any page anchors, from the Dashboard, the menu bar and the Keyboard Shortcuts hub.
8. A layout self-test suite and per-tab snapshots exist, and the full `--self-test` passes.
9. A `CHANGELOG.md` bullet is in the same commit.
10. Every touched file is under 1,000 lines.
11. Pages work at the larger text size (`general.textSize`) and in a narrow window: the tab bar falls back to labels, then icons, and nothing is clipped.

---

## 9. Verification loop (per page, from `AGENTS.md`)

```bash
./scripts/build-app.sh --fast
```

```bash
./build/Toolbox.app/Contents/MacOS/Toolbox --self-test <Feature>SettingsLayout
```

```bash
./build/Toolbox.app/Contents/MacOS/Toolbox --self-test
```

```bash
./build/Toolbox.app/Contents/MacOS/Toolbox --snapshot-ui .work/snapshots
```

```bash
pkill -x Toolbox 2>/dev/null || true; open ./build/Toolbox.app; pgrep -fl Toolbox
```

Then check by hand: each tab, the Off notice, permission states (simulated and real), the paused notice, deep links, dark mode, large text, and a narrow window. Hardware and multi-display checks: Call Controls Bluetooth (`docs/testing.md` §5) on this Mac; Window Switcher "This display only" and Window Snapper's display-connect row on the multi-display work Mac.

---

## 10. Decisions (resolved)

1. **Keep Awake header switch:** stays "After every wake" (`persistentEnabled`), as today; the section says so in one line.
2. **Recorder layout:** compact on every feature page (repeated rows and `ToolboxShortcutRow`); the full Basic / Advanced / Key header only in the Keyboard Shortcuts hub.
3. **Port Killer live list:** stays, on the Ports tab, refreshing only while that tab shows.
4. **Hyper Key tip:** one short, dismissible tip, changed centrally in `HyperKeyHintStrip` (S8).
5. **Keep Awake color:** the module's brand color (`KeepAwakeModule.accentColor`, used by header, sidebar and Dashboard) stays orange. Only this page's controls (main button, chips) use a neutral tint, so they don't look like a permission prompt.
6. **This document:** committed under `docs/`, next to `feature-roadmap.md` and the feature specs.

---

## 11. Execution

- **Branch:** `feature/settings-pages-upgrade`, cut from `feature/key-cap-shortcuts` (the pages need the key-cap recorder from `24bf199`). Local only; nothing is pushed.
- **Phase 0:** one agent in the main checkout, reviewed, then committed. Phase 0 also deletes the per-page permission UI (S1) and the orange error cards (S2), because the container takes those over. It leaves `FeatureToggleShortcutCard` in place for the pages to replace; Phase 4 deletes it.
- **Pages:** one agent per page, each in its own git worktree cut from the Phase 0 commit, run in batches: Phase 1 pages, then Phase 2, then Phase 3 plus Hyper Key.
- **What a page agent may edit:** its module folder (`Sources/Toolbox/Modules/<Feature>/`, including the module's tagline and `aboutSummary`), its pre-registered `SelfTestRunner+<Feature>SettingsLayout.swift`, and its `SnapshotRunner+<Feature>.swift`. Nothing else: not `Sources/Toolbox/UI/*`, other `Core/*` files, `CHANGELOG.md`, `AGENTS.md` or docs. If a shared part is missing something, it adds a page-local helper and reports what the shared part should gain.
- **How a page agent builds and tests:** `APP_BUNDLE=.work/Toolbox-dev.app ./scripts/build-app.sh --fast --allow-adhoc` inside its worktree, then `--self-test` and `--snapshot-ui` from that bundle (both already use a temporary config directory and skip the single-instance guard). It never builds or signs `./build/Toolbox.app` and never stops or opens the running Toolbox.
- **What a page agent hands back:** one local commit on its worktree branch, plus a report: branch name, files changed, the setting map checked against the config struct, its `CHANGELOG.md` bullet text, and anything left open.
- **Integration (main session):** merge page branches smallest first, add the `CHANGELOG.md` bullets, build with `./scripts/build-app.sh --fast`, run the full `--self-test` and `--snapshot-ui`, look at every snapshot, then restart the live app (AGENTS.md steps 1–4).
