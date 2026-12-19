# Testing & Debugging Toolbox

Follow this workflow when changing code, fixing UI bugs, or iterating on layout in Toolbox.

## 1. Pick the Fastest Verification Loop

| What you changed | Fastest useful check |
| --- | --- |
| Quick compile & single-suite test during iteration | `./scripts/build-app.sh --fast && ./build/Toolbox.app/Contents/MacOS/Toolbox --self-test <Suite>` |
| Full self-test suite (before finishing) | `./scripts/build-app.sh --fast && ./build/Toolbox.app/Contents/MacOS/Toolbox --self-test` |
| UI layout, spacing, contrast, or status icon states | `./scripts/build-app.sh --fast && ./build/Toolbox.app/Contents/MacOS/Toolbox --snapshot-ui .work/snapshots` |
| AppKit / CGGeometry layout measurement script | `swift -e '...'` for quick geometry or font-metrics checks |
| Final release, Developer ID signing, & Gatekeeper verify | `pkill -x Toolbox 2>/dev/null \|\| true && ./scripts/build-app.sh --notarize && ./build/Toolbox.app/Contents/MacOS/Toolbox --self-test && spctl --assess --type execute --verbose ./build/Toolbox.app` |

**Development vs. Release**:
- Always build and sign through `./scripts/build-app.sh` (never hand-assemble or run raw `codesign` in-place against `./build/Toolbox.app`, and never pass `--allow-adhoc` against `./build/Toolbox.app`). `build-app.sh` stages, signs inside-out, and verifies signatures before atomically swapping `./build/Toolbox.app`.
- Always iterate with `./scripts/build-app.sh --fast` (debug build, skips notarization) while fixing bugs and inspecting UI snapshots.
- Reserve `./scripts/build-app.sh --notarize` for the final release build after all tests and visual checks pass.
- Never launch `./build/Toolbox.app` if signing or `codesign --verify` fails; fix signing first.

---

## 2. Config & Process Isolation

Toolbox uses a single-instance guard at startup and reads/writes `~/.config/toolbox/config.json` and `~/.config/toolbox/pinned_clipboard.json`.

Never let automated tests mutate live user configuration or focus/kill the user's running session unnecessarily during logic checks:

1. **Built-in diagnostic modes are automatically isolated**:
   - `--self-test` and `--snapshot-ui <dir>` automatically set `NSApp.setActivationPolicy(.prohibited)`, bypass the single-instance guard, disable file watching, and route `ConfigManager.shared` into a temporary directory under `NSTemporaryDirectory()`.
2. **Manual isolated launch**:
   - Pass `TOOLBOX_CONFIG_DIR=/tmp/toolbox-dev` in the environment to test full app state changes without modifying `~/.config/toolbox/config.json`.
3. **Debug launch without Dashboard (dev-only)**:
   - Debug (`--fast`) builds accept `--no-dashboard`, which overrides `openDashboardOnLaunch` and permission-reopen launch focus for that launch only. Release builds ignore it. Launch in the background with:
     ```bash
     pkill -x Toolbox 2>/dev/null || true
     open -g ./build/Toolbox.app --args --no-dashboard
     ```
4. **Avoid stale-binary confusion (build → verify → test → clean restart)**:
   - Because `build-app.sh` atomically swaps the bundle, any previously running `Toolbox` process stays mapped to the deleted `.Toolbox.app.old.*` inode until restarted. After building and passing `--self-test` / `--snapshot-ui`, restart cleanly and verify both the binary and running PID:
     ```bash
     codesign --verify --deep --strict ./build/Toolbox.app
     pkill -x Toolbox 2>/dev/null || true
     open ./build/Toolbox.app
     pgrep -fl Toolbox
     stat -f "%Sm %N" ./build/Toolbox.app/Contents/MacOS/Toolbox
     ```

---

## 3. Visual Inspection & Self-Debugging (`--snapshot-ui`)

When changing SwiftUI views, menu bar popover layout, status icons, or color hierarchy, do not guess how the rendered output looks:

1. Build `--fast` and generate the offscreen dark-mode PNG catalog of the app's key surfaces — Dashboard variants, every module detail page, the Clipboard / Port Killer popovers, HUD toasts and other floating HUDs, Settings and software-update states, the status-bar menu, the update dialog, and the developer views (the exact PNG list is defined in `Sources/Toolbox/Core/SnapshotRunner.swift`):
   ```bash
   ./scripts/build-app.sh --fast
   ./build/Toolbox.app/Contents/MacOS/Toolbox --snapshot-ui .work/snapshots
   ```
2. Open every generated PNG (`.work/snapshots/*.png`) using your file/image viewer tool and check for:
   - Card separation, alignment, text clipping, and spacing between elements
   - Clear visual distinction between **Active** (filled status bar emblem, normal badges) and **Paused** (outlined dimmed emblem, orange/muted badges)
   - Generous hit-target padding on interactive disclosure headers (e.g., `About This Feature`)
3. Remove temporary `.work/` artifacts or keep `.work/` untracked once verification finishes.

---

## 4. Regression Testing Rules

Every bug fix or behavior change must add or extend an assertion in `Sources/Toolbox/Core/SelfTests/` (registered in `SelfTestRunner.suites` in `Sources/Toolbox/Core/SelfTestRunner.swift`):
- Use `--self-test --list` to inspect available suites and `--self-test <Substring>` for fast targeted runs.
- Failures print `[SuiteName @ File:Line]` — prefer `expectEqual(actual, expected, ...)` so mismatches report both values immediately.
- Instantiate a fresh module/state object per test scenario rather than sharing mutable state across unrelated assertions.
- **2-strike anti-loop rule:** If a test fails twice after edits, check `git diff` on the test file and inspect the exact `[Suite @ File:Line]` / runtime values before touching production code again.
- Config parsing / legacy migration (`testLegacyV1ConfigMigrationAndExtensions`)
- Shortcut spacing and key mapping (`testShortcutSpecTokensAndDisplaySpacing`)
- Master ON/OFF pause & resume lifecycle + instant zero-animation popover (`testMasterTogglePauseResumeAndInstantPopover`)
- Clipboard capture, deduplication, concealed types, pinning, and non-activating `NSPanel` behavior
- `pmset` parsing and `KeepAwakeModule` activation/deactivation
- Window Snapper geometry, drag lifecycle, style/trigger previews, and divider editor assertions in `SelfTestRunner.swift`

## 5. Manual Hardware Checks (Not Automatable)

Some behavior depends on real audio hardware and third-party apps, so `--self-test` and `--snapshot-ui` can only cover the logic (the UI warning above is rendered via a `#if DEBUG` diagnostics override). Run these by hand before a release that touches audio:

**Call Controls - Bluetooth headphone stereo**
1. Connect AirPods / a Bluetooth headset, enable the feature, and play music: confirm stereo stays rich when nothing captures the mic.
2. Join a Zoom or Teams meeting whose microphone is set to *"Same as System"*: the default input should snap back to the fallback mic, `HUDToast` should fire once, and playback quality must not collapse to call mode.
3. Repeat with that app's microphone pinned to the headset explicitly: expect the orange **"<App> is using the headset's microphone directly"** warning (Settings + Menu Bar) and exactly one toast per app per session.
4. Switch that app's microphone to *"Same as System"* and confirm the warning clears on its own once the app reopens the mic.
5. Use **Allow Headset Mic**, confirm the headset mic activates (call mode, as documented), then **Back to Stereo** restores the fallback mic; also confirm the override disappears on its own after disconnecting the headset.
6. On a Mac with no non-Bluetooth microphone, confirm Toolbox leaves the headset mic alone.
