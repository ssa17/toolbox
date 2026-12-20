# Changelog

All notable changes to Toolbox, newest first.

This file is the source of each release's **"what's new"**: at release time the
Fastfile turns the **Unreleased** section into the Sparkle release notes (shown
in the auto-update dialog), then resets the section to a fresh empty bucket.
Add a bullet under **Unreleased** whenever you ship something user-visible.

## [Unreleased]

### Added
- **App icon**: a new Fused Gear icon (TOYO Red for everyone) with 12 curated colorways, Red/Muted/Gold spanner inlays, and auto Light/Dark matching unlocked by Supporters in Settings → Appearance
- **Menu bar**: choose the Gear & Spanner or Spanner-only monochrome status bar icon in Settings → Status Bar Menu
- **Support**: a Supporter unlock sheet explains the gold inlay, colorways, auto Light/Dark, and badge, with a shortcut to customize the app icon

### Changed
- **Branding**: refreshed the Dock icon, Dashboard header, menu bar popover, update dialog, and DMG artwork to the Fused Gear design; Supporters now show the gold spanner inlay instead of the old Dock heart badge overlay
- **Settings**: remaining permission actions, Hyper Key help buttons, Keep Awake's launch switch, app list buttons and Window Snapper previews now have explanatory tooltips
- **Hyper Key**: asks before resetting a permission that is still allowed
- **Image Studio**: the default target size is 500 KB, so it matches a size chip and the popover's Hard preset
- **Call Controls**: calmer settings page with General, Shortcuts, Call Apps and Audio tabs: live status and feature cards first, every shortcut on one tab, per-app keys you can edit, and headphones in stereo with the device lists on Audio
- **Hyper Key**: calmer section on Keyboard Shortcuts: tap speed presets with Custom, a live "Try it" row, and a folded "Not working?" card with modifier-key and permission help
- **Image Studio**: calmer settings page with General, Output and Saving tabs: open button and shortcut first, summary cards for output and saving, chips instead of menus and sliders, and options that don't apply greyed out with a reason
- **Quick Screenshot**: calmer settings page with General, Editor and Saving tabs: Capture Now and the shortcut up front, a simple after-capture choice, editor styles and saving on their own tabs, and JPEG quality as preset chips
- **Port Killer**: simpler settings page with General and Ports tabs: open button and shortcut first, a two-way choice for what clicking a port does, favorites and the live list on Ports (refreshing only while that tab is open), and refresh and popover size in Fine-tuning
- **Custom Commands**: calmer settings page: compact shortcut keys in each row, an Add menu with templates, the app picker for Open app, last output folded away with its status, and the menu bar option in Fine-tuning
- **Settings**: app pickers only offer apps that can be added, and permission toasts, shortcut hints and the Keep Awake timer use plainer wording
- **Keep Awake**: simpler settings page: one Keep Awake button with its length up top, After every wake and a Method switch below, shortcut in its own section, timing details folded into Fine-tuning
- **Window Switcher**: calmer settings page: trigger and Preview up top, the quick keys shown as key caps, four plain window filters, and excluded apps folded away with a count
- **Finder Enhancer**: calmer settings page with General and Auto-Quit tabs: Finder keys first, an auto-quit card with a one-line summary, the toast and mouse button numbers in Fine-tuning, and quick wait-time chips
- **Scroll Direction**: simpler settings page: pick the device to flip first, shortcut in its own section, test pad folded away
- **Dock Click to Minimize**: simpler settings page: click action first as compact cards, excluded apps folded away, shortcut at the end, modifier keys in Fine-tuning
- **Screen OCR**: simpler settings page: Capture Now and the shortcut in one card, reading options next, the latest 3 captures with Show all, and the toast setting under Fine-tuning
- **Keyboard Lock**: calmer settings page: lock button, duration chips and mouse switch in one section, a visible safety line, and the other ways to unlock folded away
- **Keyboard Shortcuts**: shortcut fields across Toolbox now use the key-cap recorder with the floating recording HUD, and shortcut displays use the same key-cap styling
- **Feature pages**: each page now asks for macOS permissions in one place at the top. Missing required access shows **Grant Access…** and **Open Settings**, with **Reset Permission** behind "Not working?"; optional access, like Screen Recording for Window Switcher thumbnails or Window Snapper previews, is a slim line with **Allow…** and no longer turns the status badge orange
- **Feature pages**: a paused Toolbox now shows a calm "Toolbox is paused" notice with **Resume**, and a feature's error shows as one short line instead of an orange card
- **Hyper Key tip**: the Caps Lock tip on feature pages is shorter, opens setup with **Set Up**, and can be hidden for good with ✕
- **Keyboard Shortcuts**: a combo that another Toolbox shortcut, a menu item, or macOS already uses now asks first. Press it again (or click it again in **Pick**) to use it; if another Toolbox shortcut had it, that one is cleared, except from a new Custom Command or a workspace profile you haven't saved yet. Custom Commands follow the same rule, and Window Switcher's trigger is still refused

### Fixed
- **Shortcut recording**: pressing ⌃⌥⌘⌫ while recording now explains that macOS reserves it for Universal Control (and, with Hyper Key on, to hold Caps Lock + ⌫ instead) rather than doing nothing

## [1.6.17] - 2026-12-19

### Fixed
- **Dashboard**: it now comes forward only when you open it. Closing or minimizing Image Studio, the Screenshot Editor, the update dialog, or Clipboard's **Save As…** no longer brings it forward, and you return to the app you were in
- **Dock Minimize & Window Snapper**: hiding an app, a display disconnecting, or restoring a workspace no longer pulls up the Dashboard
- **Permissions**: granting a permission from a shortcut or the menu bar confirms with a toast instead of opening the Dashboard
- **Dock icon**: with **Open Dashboard on Dock click** off, clicking it brings back your open tool window

## [1.6.16] - 2026-12-18

### Added
- **Settings**: an **Input Monitoring** permission card appears only when Caps Lock Hyper Key is enabled and still needs that grant

### Changed
- **Clipboard History**: settings are reorganized into four tabs: **General** for your shortcut plus overview cards for History, Images, and the Dropdown, with dedicated tabs for the details. Copy-check speed is under **Fine-tuning** with Balanced marked as the default, switches are named for VoiceOver, and the dropdown's keys are grouped by task
- **Image Studio**: settings switches now match the custom switches used across Toolbox
- **Settings**: the Accessibility and Screen Recording cards now explain which features rely on each permission, and their granted-state **Open Settings…** buttons open the matching System Settings pane

### Fixed
- **Window Snapper**: previewing a profile now says "Already placed" only when the app window is in its zone and actually visible. Windows fully covered by another app show Ready, while Toolbox's own window on top (for example the feature page you pressed Preview from) does not count as covering it
- **DMG**: the download window no longer shows hidden helper folders or a scroll bar, and the app and Applications icons sit centered in their drop zones
- **Keyboard Shortcuts**: numpad digits now trigger the same global shortcuts as the number-row digits, with or without the Hyper Key
- **Call Controls**: the floating call pill no longer appears when you aren't on a call, and the mic shortcut now actually mutes your mic when the app in front isn't in a call, instead of showing "Mic Muted" without muting anything. Calls in another app keep the shortcut, and mute buttons in idle apps or background listening like Hey Siri no longer count as calls

## [1.6.15] - 2026-12-16

### Fixed
- **Window Snapper**: snapping a tall window into a shorter zone (Ghostty, for one) no longer stops short and reports "hit min size" when the app can fit: Toolbox now draws it in and grows it back out to fill the zone, animated at your snap speed

## [1.6.14] - 2026-12-16

### Fixed
- **Updates**: a pending update now survives quitting and relaunching: Toolbox checks again shortly after every launch and the banner, badge, and update pane stay accurate instead of disappearing or claiming "Up to date" until the next hourly check

## [1.6.13] - 2026-12-15

### Changed
- **Window Snapper**: settings rebuilt around how you move windows: snapping-method cards with inline switches on **General**, all keyboard shortcuts on one page, and auto-apply on display connect in one place with a profile picker
- **Window Snapper**: the dashboard pill and status menu stay compact: the active profile name no longer widens the dashboard card, and long profile names are ellipsized in the menu
- **Interface**: crisper hover and press feedback on buttons and switches across Toolbox

## [1.6.12] - 2026-12-15

### Fixed
- **Window Snapper**: a large window snapped into a smaller zone now stays in the zone even if the app resizes it a moment later; Toolbox re-checks for about a second and puts it back, without fighting your own drags or clicks

## [1.6.11] - 2026-12-15

### Added
- **Keyboard Shortcuts**: a new hub page to search, filter, and edit every Toolbox shortcut, with a visual key map, per-feature resets, a **Changed** filter, and press-key-to-find; features that are off start collapsed with their shortcut shown in the header
- **Toolbox**: a floating **Top** button at the bottom center of long pages (Dashboard, feature pages, Settings, Support, JSON Config) slides in and out as you scroll and tints on hover
- **Window Snapper**: a one-click **Turn Off** button for the macOS tiling tip

### Changed
- **Updates**: the What's New dialog is redesigned with a version badge, grouped notes, and styled shortcut chips; an update prompt left open now switches to the newest version, and **Update & Relaunch** is the only confirmation needed
- **Keep Awake**: changing the persistent duration while a session runs now applies immediately, and Persistent mode reliably restarts after sleep, display wake, unlock, or returning to your Mac

### Fixed
- **Keyboard Shortcuts**: the page scrolls smoothly again; resetting shortcuts to defaults no longer clears custom commands, Window Snapper profiles, or custom zones; recording a shortcut already in use now captures it and shows what is using it
- **Window Snapper**: the tiling tip is a calmer one-liner that only appears when it matters, its **Desktop & Dock Settings…** button brings System Settings to the front, and snapping a large window into a smaller zone now resizes it into the zone
- **Clipboard**: ↑/↓ arrow keys scroll the detail preview when viewing a long copied item

## [1.6.10] - 2026-12-09

### Changed
- **Window Snapper** — Workspace Profile Editor now uses a single primary **Save** button (removing **Save & Apply**), and active profiles keep a dedicated **Restore** button alongside **Apply** in both Settings and the menu bar popover

### Fixed
- **Window Snapper** — connecting an external monitor reliably triggers auto-apply Workspace Profiles even after lock/sleep transitions or rapid display reconfiguration bursts
- **Window Snapper** — restoring a previous workspace preserves original window positions across re-applies, restores interleaved window layering, clamps windows from disconnected displays onto surviving screens, and retries cross-display placement

## [1.6.9] - 2026-12-09

### Added
- **Shortcut Picker & Chord Switch** — every shortcut row now features a fixed-width Basic / Advanced chord switch and Key picker above the clickable shortcut preview, with a visual keycap grid highlighting used or macOS-reserved keys and a Hyper Key setup tip until enabled
- **Window Snapper** — directional arrow cycling now includes a centered third as its fourth step (half, two-thirds, third, then centered third)
- **Quick Screenshot** — Compress now auto-compresses when HEIC/JPEG is a clear win and previews the target size, or keeps the lossless original if already optimized

### Changed
- **Hyper Key & Standardized Shortcuts** — Caps Lock Hyper Key now works with a single toggle (hold for `⌃ ⌥ ⌘`, quick tap for Caps Lock), default shortcuts across Clipboard, Keep Awake, Screen OCR, Custom Commands, and Call Controls standardize on the Hyper Key chord, and toggle shortcuts sit at the top of Keep Awake, Dock Click to Minimize, and Scroll Direction
- **Clipboard & Call Controls** — deleting unpinned clipboard items no longer asks for confirmation, and Call Controls removes the redundant Presets dropdown in favor of the visual shortcut picker

### Fixed
- **Port Killer** — the floating popover now closes automatically after stopping a port, and cancelled admin prompts no longer leave rows spinning
- **Quick Screenshot** — Compress & Copy keeps the editor open when the image is already optimized

## [1.6.8] - 2026-12-07

### Added
- **Keep Awake** — persistent mode in the dashboard, menu bar, and page header keeps your Mac awake for its own set duration after each wake, while the quick-action Temp Timer button starts a separate temporary session
- **Finder Enhancer** — configurable mouse side/thumb buttons (default back = button 3, forward = button 4) navigate Finder history with ⌘[ / ⌘] when the cursor is over a Finder window

### Changed
- **Screen OCR** — shows a "Recognizing text…" toast while recognition runs, upgrading to "Still recognizing… First run can take a moment" if the first-run engine warm-up is slow, so long captures no longer look like a hang
- **Finder Enhancer** — Settings page is quieter: custom button numbers and the auto-quit app list sit behind collapsed "Advanced" disclosures
- **Window Snapper**: removed the "Hide other apps" profile option so unlisted apps stay visible when applying Workspace Profiles

### Fixed
- **Call Controls** — dragging the floating mic/camera pill now follows the handle smoothly instead of snapping back to its old corner mid-drag
- **Keep Awake**: Persistent Keep Awake and Temp Timer now track their own sessions independently, and a session always lasts at least its chosen duration even on an idle Mac
- **Window Snapper**: disconnecting a monitor no longer re-applies auto-apply Workspace Profiles or lets relocated windows cover what you were viewing on unset displays

## [1.6.7] - 2026-12-03

### Added
- **Deep-Link Navigation** — "Open Feature" in Keyboard Shortcuts and the Call Controls floating pill jump straight to the matching settings section with an accent highlight flash, and module pages now lead with their Shortcut section

### Changed
- **Keep Awake** — redesigned as an on-demand timer with a live countdown, calmer Next Nudge status card, and inactivity reset that ignores synthetic cursor nudges
- **Status Bar Menu** — slimmer default layout with a **Customize Menu…** shortcut, Call Controls quick actions tied to menu visibility, and Ports / Hyper Key rows removed from defaults

### Fixed
- **Dashboard & Image Studio** — changing settings in the Dashboard no longer hides the window behind other apps when Image Studio's shortcut is off, and Image Studio no longer flashes stale previews or cleared batch summaries
- **Window Snapper** — workspace profiles reliably raise and focus their apps from shortcuts or the menu bar, restoring returns covered windows to their prior order and focus, and asymmetric layouts place all cells on non-2×2 grids
- **Keyboard Shortcuts & Hyper Key** — holding Caps Lock (Hyper Key) while recording a shortcut shows live modifier pills without triggering active Call Controls bindings
- **Custom Commands & Port Killer** — long-running or verbose commands time out cleanly with "Show toast" honored, and Port Killer re-verifies processes before signaling them
- **Window Switcher, Clipboard & Quick Screenshot** — fixed stale thumbnails/targeting on reused window numbers, moved full clipboard image loading off the main thread, and refined Quick Screenshot drag annotations, pinned window closing, and `~` path formatting

## [1.6.6] - 2026-11-30

### Added
- **Image Studio & always-ready utility tools** — Image Studio, Quick Screenshot, Screen OCR, and Port Killer are now always available on demand from the Dashboard, menu bar, and module pages; Image Studio opens centered in a `960×640` resizable native window (batch compressor, `Max Side` / `Scale %` / `Exact W×H` / `Target Size` resizer, crop/rotate studio with `⌘Z`/`⇧⌘Z` undo, EXIF/GPS stripping, atomic overwrite with Trash backup)
- **Quick Screenshot & Clipboard `Compress & Copy`** — compress and copy directly from the Quick Screenshot editor output bar and from Clipboard Image History, routed through Image Studio

### Changed
- **Image Studio** — closing the window now clears the batch and preview cache, so the next time you open it starts clean
- **Image Studio** — new **Compress To** presets (Light ≤ 2 MB / Hard ≤ 500 KB / Aggressive ≤ 100 KB) at the top of the inspector with inline quality warnings, and expanded tooltips and help text across the studio

### Fixed
- **Image Studio** — ratio-locked crop presets no longer cancel edge drags; dragging a side resizes proportionally with the opposite edge anchored

## [1.6.5] - 2026-11-27

### Added
- **Quick Screenshot (`⌃ ⌥ ⌘ 5`)** — capture any area or window into a floating editor with per-tool remembered defaults, arrows, shapes, spotlights, customizable text pills, numbered badges, crop, Beautify gradient frames, Pin on Screen, pinch/scroll zoom, and one-click copy, save, or share
- **On-Device Auto-Redact & OCR** — detect and redact API keys, secret files, recovery codes, emails, and cards 100% locally with Apple Vision and a review tray, choose Pixelate, Blur, Solid, or Smart Erase (permanently flattened on export), or copy extracted text in one click
- **Keyboard Shortcuts Hub & Caps Lock Hyper Key** — browse, search, test, and resolve conflicts across every Toolbox shortcut in one dedicated sidebar view (with a Visual Key Map and Press-Key-to-Find), and optionally turn Caps Lock into a dual-role Hyper Key
- **Window Switcher (`⌥ Tab`)** — cycle through individual open, minimized, and hidden-app windows in a `⌘ Tab`-style horizontal thumbnail strip or compact list with `/` type-to-filter and instant Close (`W`), Minimize (`M`), Hide (`H`), and Quit (`Q`) actions

## [1.6.4] - 2026-11-26

### Added
- **Finder Enhancer** — move files in Finder with `⌘ X` → `⌘ V`, open selected items with `Return` (or rename with `F2`), and optionally auto-quit allowlisted or non-excluded apps after their last window closes
- **Clipboard Image History** — capture screenshots and copied images with thumbnails, filters, pinning, instant paste, Save As export, and configurable local cache limits

### Changed
- **Clipboard** — after deleting an item, the highlight moves to the item below it (or above it) instead of jumping back to the top of the list

### Fixed
- **Status Bar** — the "Toolbox (Active)" tooltip no longer lingers away from the menu bar; the icon and popover header now show the Active/Paused state
- **Window Snapper** — locking or letting displays sleep no longer re-applies the auto profile or flashes a loading toast, and turning it on at startup no longer re-applies unchanged display setups

## [1.6.3] - 2026-11-26

### Added
- **Bluetooth Headphone Stereo** — Call Controls can keep AirPods and Bluetooth headsets in rich stereo by using your Mac or USB microphone instead of the headset's, so music and video no longer drop into muffled call audio or the "hearing yourself" effect
- **Microphone To Use Instead** — choose which microphone apps capture from while your headphones stay in stereo, defaulting to Auto (USB, then built-in)
- **Allow Headset Mic** — switch to the headset's own microphone for as long as it stays connected, then Toolbox resumes protecting stereo on its own
- **Clear guidance when an app takes over** — if an app such as Teams grabs the headset microphone for itself, Call Controls names that app and the exact setting to change, instead of quietly failing

## [1.6.2] - 2026-11-25

### Added
- **Window Snapper (Multi-Display Profiles)** — design 1-, 2-, and 3-display layout variants inside one Workspace Profile, choose a profile to auto-apply when monitors connect, set an Always Extend or Always Mirror display-connect preference, identify screens on-screen, capture open windows into a view, and swap External 1 & 2 in one click
- **Window Snapper (Smooth Profile Transitions)** — choreographed entry, reposition, and exit animations across profile switches and display changes, paired with an instant display-detect and loading HUD pill

### Changed
- **Window Snapper (Profiles & Top Edge Panel)** — decluttered profile cards and a calmer Profile Editor with drag-to-assign apps, drag-to-swap zones, an auto-collapsing layout picker, Save & Apply, and a refined frosted-glass Top Edge Panel with smooth drop-down arrival
- **HUD Toasts** — upgraded floating toasts with tinted icon badges, subtitles, and smooth fade-in transitions

### Fixed
- **Window Snapper** — prevented duplicate or orphaned app rules from launching unintended apps, eliminated window flashing while connecting displays, and ensured Save & Apply always applies the profile instead of toggling restore
- **Dock Minimize** — moved Dock icon inspection to a background cache so Dock clicks stay responsive without stalling input delivery

## [1.6.1] - 2026-11-23

### Added
- **Software Updates** — link to the full release notes on GitHub from the update dialog, the pending-update card in Settings, and the About Toolbox section, so you can see what's new even when you're up to date

### Changed
- **Window Snapper** — pressing an active Workspace Profile again restores the previous workspace from every activation path — keyboard shortcut, Apply button, and status bar menu — with a **Restore** affordance (button label + status bar pill) when a restore is available

## [1.6] - 2026-11-22

### Added
- **Window Snapper** — snap windows with magnetic edges & corners, a Top Edge Panel with frosted glass panes for filling empty slots, customizable per-display grids with a 1:1 on-screen divider editor, smooth window glide animations, hold-to-preview keyboard shortcuts (plus a Rectangle-style preset), 1:1 on-screen previews on style & trigger controls, and one-click Workspace Profiles with shortcut toggle-restore and display auto-apply
- **Appearance (Text Size)** — choose **Small**, **Standard**, **Large**, or **Extra Large** text in Settings to scale typography live across windows, popovers, the JSON editor, and HUDs
- **Compact Window & Navigation** — shrink Toolbox down to `340×300 pt` with an auto-collapsing sidebar, switch between **Compact** and **Detailed** Dashboard cards, and navigate back/forward via mouse buttons, swipes, toolbar arrows, or `⌘ [` / `⌘ ]`
- **Clipboard & Keyboard Lock** — drag or press `⌘ ↑` / `⌘ ↓` to reorder pinned clipboard items (driving `⌘ 1–9` quick paste), and lock input for up to **5 minutes** in Keyboard Lock

### Changed
- **Visual & Readability Refresh** — consistent dark theme across every Mac, higher-contrast cards, switches, badges, and buttons, larger HUD toasts, subtle press feedback, and clearer minimum text sizes
- **Status Bar Menu & Popovers** — upgraded frosted popover backdrops with hover highlights, smooth section collapse/expand keeping switches anchored, Clipboard split into **Pinned** and **Recent** sections, and redesigned Keep Awake, Keyboard Lock, Call Controls, Scroll Direction, and Settings layouts

### Fixed
- **Window Snapper** — eliminated false unsnaps while selecting text, stabilized Electron/custom-titlebar drags and single-resize unsnap restoration, prevented accidental Top Edge Panel opens when dragging down from Maximize, and ensured `⌫`/`Esc` cleanly cancels keyboard snap previews
- **Status Bar Menu & Modules** — kept the menu-bar popover from pulling Dashboard forward or jumping height when paused, fixed case-insensitive Dock exclusions, disabled actions with clear hints while paused, and cleaned up Shortcut Recorder focus handling

## [1.5] - 2026-11-19

### Changed
- **Software Update** — the update dialog is wider and shows release notes with proper formatting (group headings, bullets, and bold lead-ins) instead of raw Markdown, and the Dashboard banner and status-bar menu now show the download size when a new release is detected
- **Main Window** — increased the default Dashboard window size so the 3-column module grid and detail pages fit comfortably on open
- **Support Toolbox** — moved support links to a dedicated **Support Toolbox** sidebar page with prominent **Sponsor on GitHub** and **Support on Ko-fi** cards, a **Free Ways to Help** card grid, a high-five confetti button, and an honor-system **Supporter ♥** badge (shown in the sidebar, Settings, window titlebar, and a custom gold-accented Dock icon)

### Fixed
- **Dock Click to Minimize** — Dock icons can be dragged to reorganise again; the click action now waits for the release and yields to the Dock whenever you drag, instead of firing on press and swallowing the gesture
- **Accessibility & Permission Flow** — fixed a crash when closing the Accessibility explanation sheet, a Mac-wide input freeze when revoking Accessibility in System Settings, and a duplicate Accessibility prompt at startup; permission state no longer goes stale after changes in System Settings, and the Dashboard setup banner walks through Accessibility → Screen Recording step by step and returns you to Toolbox

## [1.4] - 2026-11-17

### Added
- **Screen OCR (`⇧ ⌘ 0`)** — drag-select any area of the screen to copy unselectable text or decode QR/barcodes with on-device Apple Vision OCR, with fast/accurate modes, line-break and toast options, and a recent-captures list in Settings
- **Developer Tools** — a dedicated Screen OCR section with a stage-by-stage live capture test that pinpoints exactly where a capture fails, permission and environment inspection, an offline recognition self-check, and OCR event history
- **Support Links** — GitHub Sponsors and Ko-fi links under Settings → About Toolbox

### Changed
- **Call Controls** — camera on/off is now tracked alongside mic mute so the floating pill and the call session stay consistent when video toggles, all mapped call apps are monitored at once, and the pill shows a short app name for the video target
- **Screen OCR** — recognizes more of the screen and keeps its structure: small text in large captures is no longer silently dropped, and multi-line selections come out as real lines and paragraphs instead of one merged line

### Fixed
- **Screen OCR** — a capture that finishes after the module is disabled or the app is paused no longer writes to the clipboard, and empty results no longer false-positive on dark-themed UIs (terminals) as "screen might be blank"; failed captures are kept on disk for Reveal / Re-analyze in Developer Tools
- **Call Controls** — browser-hosted web calls (Google Meet, Zoom web, etc.) no longer press the browser's own menu items by mistake, and the floating pill lands on the correct screen when pinned near a shared monitor boundary

## [1.3] - 2026-11-16

### Added
- **First-Open Accessibility Prompt** — explains on first launch which features use Accessibility (and what still works without it), with preview and reset controls in Developer Tools

### Changed
- **Dashboard & Readability** — refreshed the Accessibility banner, increased card and text contrast across the Dashboard and settings, and renamed **Clean Lock** to **Keyboard Lock** with clearer copy

### Fixed
- **Menu Bar & Multi-Display** — the status bar menu now stays open reliably when Toolbox is in the background, and the window opens on the display where your cursor is
- **Clipboard Popover** — the search field auto-focuses on open so keys filter immediately (no alert beeps), arrow-key scrolling works in both directions, and closing the full-text preview with Left Arrow keeps your exact row and scroll position
- **Port Killer** — the search box auto-focuses on open so you can type to filter or press `↓` to select rows immediately
- **Call Controls** — in-app mute status syncs cleanly when joining calls, the **Also Mute macOS Hardware Mic** toggle works in all scopes, idle background chat windows no longer hijack mic/video toggles during an active Slack call, and the floating pill only appears during real calls
- **DMG Installer** — removed white borders around the Finder window in the installer backdrop

## [1.2] - 2026-11-15

### Added
- **Call Controls (`⌃ ⌥ ⌘ M` / `⌃ ⌥ ⌘ V`)** — unified global Mic and Video shortcuts that mute your system microphone and control FaceTime, Microsoft Teams, Zoom, Slack, Google Meet, Discord, or custom call apps, paired with a draggable floating Mic/Camera status pill, output device cycling, and auto-mute while typing
- **Clean Lock** — temporarily lock your keyboard (including media, volume, and brightness keys) and mouse/trackpad input for `10s`–`3m` with a center-screen countdown and `Hold ⌃ ⌥ ⌘ Esc (3s)` emergency unlock
- **Clipboard History** — keep recent unpinned clipboard items across restarts by default, with a toggle in Privacy & Cleanup
- **Developer Tools** — added live background update schedule diagnostics and a Call Controls simulation and telemetry workspace

### Changed
- Expanded the **Dashboard** module grid up to 3 columns on wider windows and standardized **HUD Toast** height across all status icons

### Fixed
- Stabilized the Call Controls floating pill position when toggling Mic or Camera and fixed a crash when closing the pill

## [1.1] - 2026-11-15

### Added
- **Port Killer (`⌃ ⌥ ⌘ P`)** — inspect active listening TCP ports, pin favorite dev ports, and stop or force-kill stuck servers in one click with macOS authorization when needed
- **Status Bar Menu** — choose which features, quick actions, and custom commands appear in the menu-bar popover, and reorder features in Settings
- Global toggle shortcuts for **Dock Click to Minimize** and **Scroll Direction**, plus `⌘ 1`–`⌘ 9` quick-paste in the Clipboard History popover
- **Developer Tools** — hidden PIN-gated workspace in Settings & About for simulating software updates and release notes, testing toasts and Accessibility states, monitoring live module events and window order, testing global hotkeys and config diffs, and verifying code signing and Gatekeeper health

### Changed
- Inline click-to-record shortcut controls across all modules with F-key and arrow-key support, clear/reset buttons, and one-click conflict resolution
- Streamlined **Custom Commands** layout with compact expandable rows, a collapsible builder, top-positioned output, and a menu-bar toggle

### Fixed
- Confined the **Scroll Direction** test pad to the sample list bounds so scrolling elsewhere on the settings page works normally
- Centered the software update dialog cleanly over the Toolbox window across all download and install stages

## [1.0] - 2026-11-14

### Added
- **Dock Click to Minimize** — click the active app's Dock icon to hide its windows Windows-style (without cluttering the minimized Dock tray) and click again to bring them straight back, plus send-to-back and minimize modes
- **Clipboard History (`⌘ ⌥ V`)** — searchable floating clipboard dropdown with keyboard navigation, pinning, custom labels, password-manager filtering, and optional auto-paste
- **Keep Awake (`⌘ ⌥ K`)** — reads `pmset` display sleep timing and nudges the cursor just before sleep and/or holds an IOKit power assertion for a quick timer or indefinitely
- **Scroll Direction** — flip classic wheel-mouse scroll direction without touching trackpad or high-resolution scrolling
- **Custom Commands** — bind global shortcuts to shell scripts, apps, URLs, or text snippets with optional toast feedback
- **Menu-bar quick popover & JSON Config** — toggle Toolbox or individual modules, trigger actions from the menu bar, and edit `~/.config/toolbox/config.json` with live reload
- **Inline update checker & custom update dialog** — silent inline progress bar, version badge, and last-checked timestamp in Settings, paired with a dark update dialog and persistent indicators across the sidebar, dashboard strip, and menu bar when a release is available
