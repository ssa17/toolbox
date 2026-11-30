# Local Image Compressor & Cropper — Feature Spec

> **Status:** Shipped · **Module:** `Modules/ImageCompressor/` (shared encoding in `Core/ImageEncoding.swift`) · **Parent:** [Toolbox Feature Roadmap](../feature-roadmap.md)
>
> **Spec v2.1** — plan-review complete and post-review fixes applied. Decisions are recorded as *ratified* or *open* in [Hardening Notes & Open Decisions](#hardening-notes--open-decisions) and the implementation is phased in [Phased Rollout](#phased-rollout). v2.1 fixes: HEIF alpha constant removed (does not exist) · sniffing API corrected (`CGImageSourceGetType`) · IPTC keep whitelist (location-bearing tags dropped) · `sizingMode` default `.noCap` · two-layer regression guard · 16-bit/HEIF-16-bit claims hedged · paste/drop parity · AVIF retention fallback · single-frame GIF row · `com.png` typo.

### Purpose & User Value
Students, writers, and developers frequently need to shrink oversized screenshots or photos for assignments, GitHub issues, Notion, or email attachments (especially **"make this ≤ 200 KB"**), crop out sensitive edges, and strip EXIF/GPS location metadata—without uploading private images to random web compressors. **Local Image Compressor & Cropper** (`⌃ ⌥ ⌘ I`) provides a 100% offline, zero-permission floating drop-zone, batch compressor, and cropper powered by native `ImageIO` and `CoreImage`.

### User Flows & UX
- **Floating Compressor & Cropper Popover (`⌃ ⌥ ⌘ I` or Menu Bar / Settings):**
  - Opens a non-activating `NSPanel` (`~520 × 520` pt, hosted in `PointerCursorHostingView`, see *Popover Mechanics* below) whose drop zone accepts:
    - **Drag & drop** — one or many image files, a **folder** (non-recursive by default; `Include subfolders` setting), or images dragged from other apps (file promises materialized to temp storage).
    - **`⌘ V` paste** — pasted image data (`.png` / `.jpeg` / `.heic` / `.tiff`, matching the Clipboard module's accepted types) or pasted image file URLs.
    - **`Choose Files…`** — `NSOpenPanel` (the one user action that temporarily activates the app; see *Hardening Notes*).
    - **`DropShelf` hand-off** — the Drop Shelf "Optimize Images" quick action opens the popover pre-loaded with the staged images (`ImageCompressorModule.open(with: [URL])`, only when the module is enabled).
  - **Mode 1 — Batch Compress:**
    - Each dropped image gets a row: downsampled thumbnail, filename, **`Before → After`** byte sizes, **`% saved`**, and transformation badges (e.g. `EXIF+GPS stripped`, `P3 → sRGB`, `16-bit → 8-bit`, `1 of 8 frames`, `Already optimized`, `Target not met (best 180 KB)`).
    - Controls (shared state with Mode 2): Output format (`Keep Original`, `JPEG`, `PNG`, `HEIC`, and `AVIF` — AVIF only when the runtime writability probe reports the OS can write it), Quality slider (`10%–100%`, `Light 50 / Balanced 78 / Max 95` presets; **disabled with a "PNG is lossless" label when the output is PNG**), Sizing (`No cap` / `Max dimension: 2048/1600/1280/800 px` / **`Target size: ≤ N KB/MB`** with `100 KB / 200 KB / 500 KB / 1 MB / 2 MB / 5 MB / custom`), **Strip EXIF & GPS** toggle (ON by default) with an opt-in **Keep IPTC title/copyright** sub-toggle, and **Opaque background** (`White` / `Black`) for alpha→JPEG compositing.
    - Control changes re-encode the **largest item only** (debounced ~150 ms) and refresh its `After` size **and** preview thumbnail with an `≈` marker; other rows are marked stale until Apply.
    - **Batch summary bar:** total Before / After bytes, overall `% saved`, per-error count, then Apply.
  - **Mode 2 — Quick Crop & Rotate** (single image — click a row, or drop exactly one image with "Crop directly"):
    - Live crop canvas with draggable handles, aspect presets (`Free`, `1:1`, `4:5`, `2:3`, `3:4`, `3:2`, `16:9`, `9:16`, `21:9`, `Custom W×H px`), live output pixel readout + estimated size, `Rotate 90° CW` / `Rotate 90° CCW` / `Flip H` / `Flip V` buttons, and **Undo (`⌘ Z`) / Redo (`⇧ ⌘ Z`) / Reset** over the full rotate/flip/crop operation stack.
    - **Keyboard map** (panel is key, never activates the app): `⌘ V` paste · `⌘ C` copy result · `⌘ S` save · `Return` apply crop · `Esc` close · `⌘ Z` / `⇧ ⌘ Z` undo/redo · `⌘ 0` reset all ops · arrows nudge crop rect 1 px, `⇧` + arrows 10 px.
  - **Outputs (per item or Apply-all; default is the `Save action` setting):** `Copy to Clipboard (⌘ C)` · `Save Alongside` · `Save to Folder…` · explicit **`Overwrite Originals`** (atomic; see *Output Naming & File Operations*). Apply-all shows the batch summary, toasts the totals, and closes if `closeAfterApply`.
  - **Result reporting:** the toast/summary states what happened, per item — metadata stripped or kept, color-space/bit-depth conversions, frame reduction, already-optimized, and target-size best-effort — never a silent no-op.
- **Settings View (`ImageCompressorSettingsView.swift`):**
  - Built with `FeatureSection`, `SettingRow`, `Divider()`, `ShortcutRecorderView`, and `.pointerCursor()` on all controls.
  - **Shortcut & Defaults:** global shortcut (`ShortcutRecorderView`), `Default output format`, `Default quality` slider, `Default sizing` picker (+ dependent max-dimension / target-size controls), `Strip EXIF & GPS metadata` toggle, `Keep IPTC title/copyright` toggle (enabled only when strip is ON), `Opaque background for JPEG` picker.
  - **Save Behavior:** `Save action` picker (`Save alongside with suffix`, `Copy to clipboard`, `Save to folder`, `Overwrite originals`), `Filename suffix` field (`-compressed`), `Default save folder` picker, `Back up originals to Trash when overwriting` toggle (enabled only for overwrite), `Show toast` toggle, `Close popover after apply` toggle.
  - **Batch Behavior:** `Max items per batch` stepper (`5–100`, default `50`), `Include subfolders when a folder is dropped` toggle.

### Files to Create
- `Sources/Toolbox/Core/ImageEncoding.swift` (shared PNG/JPEG encode, alpha flattening onto configurable opaque background, filename sanitization, and collision-free URL helpers shared with Quick Screenshot)
- `Sources/Toolbox/Modules/ImageCompressor/ImageCompressorModule.swift` (lifecycle, panel, shortcut, temp sweep, health check, Quick Screenshot / Clipboard / Drop Shelf hand-off entry points)
- `Sources/Toolbox/Modules/ImageCompressor/ImageProcessingEngine.swift` (pipeline, format probe, target-size search, regression guard, atomic overwrite)
- `Sources/Toolbox/Modules/ImageCompressor/ImageCompressorBatchRunner.swift` (sequential batch, cancellation, preview cache)
- `Sources/Toolbox/Modules/ImageCompressor/ImageCompressorDropHostView.swift` (`NSDraggingDestination` host view)
- `Sources/Toolbox/Modules/ImageCompressor/ImageCompressorPopoverView.swift` (drop zone, batch rows/summary, controls, output bar)
- `Sources/Toolbox/Modules/ImageCompressor/ImageCompressorCropView.swift` (crop canvas, aspect presets, rotate/flip, undo/redo — intentionally separate from Quick Screenshot's annotation-time crop)
- `Sources/Toolbox/Modules/ImageCompressor/ImageCompressorSettingsView.swift`
- **Build link check:** `ImageIO` and `CoreImage` are **already** linked in `Package.swift` (verified); verify `.linkedFramework("UniformTypeIdentifiers")` is present (add if missing).

### Module Metadata
- `id`: `"image_compressor"`
- `name`: `"Image Compressor"`
- `tagline`: `"Compress, resize, strip EXIF/GPS metadata, and crop images 100% offline with zero permissions."`
- `symbolName`: `"photo.badge.arrow.down"`
- `accentColor`: `Color.teal`
- `category`: `.productivity`
- `requiresAccessibility`: `false`

### Technical Design & macOS APIs
1. **Native `ImageIO` / `CoreImage` Pipeline (`ImageProcessingEngine`).**
   - **Canonical pipeline order (invariant — crop must see upright pixels, and metadata is only stripped last from the final image).** The numbered order is a *logical* phase ordering, not a literal call sequence — bit-depth conversion physically happens inside the step-5/6 render, and metadata stripping physically happens at encode (step 12).
     1. **Ingest & sniff** — read file bytes; determine the real type from **decoded data** via `CGImageSourceCreateWithData` + `CGImageSourceGetType(source)` (never trust the extension; mismatch → `Type is actually JPEG` badge, processing uses the detected type). (`CGImageSourceCopyTypeIdentifiers()` is the framework's *readable-set* query — it is not a per-source type detector and must not be used here.)
     2. **Reject** — 0-byte files, undecodable data, 0×0 images, and images `> 100 MP` become per-item **error badges** and the batch continues (no crash in `CGImageSource`).
     3. **Frame check** — `CGImageSourceGetCount() > 1` (GIF, APNG, multi-page TIFF, multi-frame HEIC) → process **frame 0 only** + `1 of N frames` badge.
     4. **Decode** to `CGImage`.
     5. **EXIF orientation baking** — read `kCGImagePropertyOrientation`; when ≠ 1, render upright via `CIImage.oriented(forExifOrientation:)`; output is written with orientation `1` (or omitted) so rotated iPhone photos are never sideways.
     6. **User transforms (crop mode only)** — rotate/flip operations apply to the upright pixels (90° rotations swap width/height); **then** the crop rect is applied in *current* pixel space. The canonical no-crop pipeline skips step 6.
     7. **Sizing** — `No cap`: none. `Max dimension`: proportional downscale only when `max(width, height) > cap` (**never upscale**). `Target size`: see below.
     8. **Metadata** — when `stripMetadata == true`, the destination properties copy only the ICC profile (via `CGColorSpace`, when present) and orientation `1`, omitting `{Exif}`, `{GPS}`, `{TIFF}`; `{IPTC}` is also omitted **unless** `keepIPTCCopyright == true`, in which case only the whitelisted caption/copyright tags are preserved (e.g. title, caption, copyright, by-line) — location-bearing or custom IPTC tags are still stripped. GPS/Exif are never preserved.
     9. **Color space** — CMYK or other non-RGB sources are converted to **sRGB** + `Profile: CMYK → sRGB` badge; wide-gamut RGB (Display P3 / Adobe RGB) is preserved when the encoder supports the profile, otherwise converted to sRGB + badge. Never silently wash out colors.
     10. **Bit depth** — sources deeper than 8-bit (16-bit PNG/HEIC, Photoshop exports) are down-converted to 8-bit during the step-5/6 render (the `CIImage` render is 8-bit; all ImageIO encoders in use here are 8-bit) + `16-bit → 8-bit` badge (see *Hardening Notes*).
     11. **Alpha** — when the *effective* output format is **JPEG** and the image has alpha, composite onto `jpegAlphaBackground` (`white` default / `black`) **before** encoding — this covers *every* JPEG output path, including the WebP/APNG keep-original fallbacks.
     12. **Encode** — `CGImageDestinationCreateWithData` + `kCGImageDestinationLossyCompressionQuality` (HEIC honors the same property; HEIC preserves alpha natively when the source `CGImage` has an alpha channel — no special property is required. Only JPEG composites onto the opaque background.)
   - **Target-size mode:** if `sizingMode == .targetSize`, wrap step 7+12 in a search loop: for lossy outputs (JPEG/HEIC/AVIF) binary-search quality over `0.10–0.95` (≤ 6 iterations) until bytes ≤ target; if the minimum quality still exceeds target, binary-search the max dimension (≤ 5 iterations); if still over (tiny images), deliver the smallest result + `Target not met (best N KB)` badge. For **PNG** (lossless) the search runs on max dimension only.
   - **"Already optimized" regression guard (scoped):** two layers. **(a) Short-circuit** — a true no-op is detected before any decode (no crop/rotate/flip requested, resize did not fire, effective format equals the source's real format, no strip requested or nothing to strip): the engine reuses the **original bytes** verbatim, badges `Already optimized`, and does no decode/encode/write. **(b) Post-encode** — otherwise, if the encoded bytes `>=` the original bytes (e.g. a lossless PNG re-encode), the engine reuses the original bytes and badges `Already optimized`. Any explicit format change, crop, resize, or requested strip always produces a fresh encode — a larger-but-stripped file is still the user's intent.
   - **Format writability probe:** at engine init, snapshot `CGImageDestinationCopyTypeIdentifiers()` into a `Set<String>`. The output picker offers `Keep Original` + `JPEG` / `PNG` / `HEIC` + `AVIF` **iff** `public.avif` is in the set. **No format is assumed writable beyond what the probe reports** (the macOS writable set varies by OS release — macOS 26 exposes 22 types, including `com.microsoft.bmp` and `public.avif`; `org.webmproject.webp` has never been in it).
   - **Keep-Original resolution table** (input real-type → effective output):

     | Input (sniffed) | Effective output (Keep Original) |
     |---|---|
     | `png`, `jpeg`, `heic`, `tiff`, `bmp` | same format — if the probe reports the format writable; otherwise fall back like WebP |
     | `webp` | decode-only in ImageIO → alpha? `png` : `jpg` (extension always matches the bytes actually written) |
     | `apng` | multi-frame → frame 0 → alpha? `png` : `jpg` + `1 of N frames` badge |
     | `gif` | same format (probe-gated); multi-frame → frame 0 + `1 of N frames` badge; if the probe says unwritable → alpha? `png` : `jpg` |
     | multi-page `tiff` | frame 0 → single-page `tiff` + `1 of N pages` badge |
   - **Safety:** previews are downsampled via `CGImageSourceCreateThumbnailAtIndex` so the UI stays responsive for huge images.
2. **Batch Runner (`ImageCompressorBatchRunner`).**
   - **Sequential, single-flight** processing inside `Task.detached(priority: .userInitiated)`: only one image is decoded/encoded at a time, so peak memory is bounded by one `100 MP` input regardless of batch size (a 50-item batch never balloons to 50 decoded buffers).
   - Per-item state machine: `queued → processing → success | alreadyOptimized | error(reason) | cancelled`, surfaced live in the rows.
   - **Preview cache:** each preview encode is written to `FileManager.default.temporaryDirectory/toolbox-imgcomp-<sessionUUID>/` with owner-only `0600`, key by (item hash, settings hash). Control changes invalidate the hash — the largest item re-encodes live (debounced) and shows `≈`; **Apply** re-uses the cache when settings are unchanged, otherwise re-encodes sequentially, so results always match the settings the user sees.
   - **Cap:** drops beyond `maxBatchItems` (default 50) are rejected with a toast; folder enumeration is capped the same way (first N in sort order, with a note row).
   - **Cancellation semantics (defined):** on popover close, module `stop()`, or Toolbox pause — the **in-flight item finishes** (an ImageIO encode cannot be safely aborted mid-encode), `Task.checkCancellation()` gates every subsequent item (marked `cancelled`), and completed results stay in the list. No item is half-written: file outputs only land after a successful, fully-finalized encode.
3. **Popover Mechanics.**
   - `NSPanel` subclass: `styleMask [.nonactivatingPanel, .titled, .fullSizeContentView]`, `hidesOnDeactivate = false`, `acceptsMouseMovedEvents = true`, `level = .popUpMenu`, `collectionBehavior [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]`, **`canBecomeKey = true`** — a non-activating panel that becomes *key* on click receives `⌘ V` / `Return` / `Esc` / arrows / `⌘ Z` **without ever activating Toolbox** (deliberately different from Quick Screenshot's key/activating editor *window*; see *Hardening Notes*).
   - **`ImageCompressorDropHostView: NSView`** (mirrors the `NSDraggingDestination` host view specified in [`drop_shelf.md`](drop_shelf.md) — the `DropShelfDragHostView` it describes does not exist yet) implements `NSDraggingDestination`, registering `[.fileURL, .URL, .png, .tiff]` + `NSFilePromiseReceiver.readableDraggedTypes`; the SwiftUI content is hosted inside it via `PointerCursorHostingView`. File promises (Photos/Safari drags) materialize into the session temp dir with sanitized filenames.
   - **Paste:** reads `NSPasteboard.general` — accepts `.png` / `.jpeg` / `.heic` / `.tiff` data and `.fileURL` items resolving to images (matching the Clipboard module's accepted types); **dedup** against current rows by SHA-256 of content (pasted data) or resolved file URL (files + drops).
   - **`Choose Files…`:** temporarily `NSApp.activate(ignoringOtherApps:)` + `NSOpenPanel`, then refocus the popover — the only interaction that activates the app (documented in *Hardening Notes*).
   - **Dismissal:** like `DropShelf`, **no auto-dismiss on outside click while items are staged** (the user must be able to switch apps to paste from); dismiss via `Esc`, the close button, or `closeAfterApply` after an apply.
   - Hover tooltips live in a separate `ignoresMouseEvents = true` child `NSPanel` per the repo's non-activating popover convention.
4. **Output Actions.**
   - **Copy to Clipboard:** writes the encoded image to `NSPasteboard.general` as **TIFF + PNG** (plus the native UTType representation when the output is a lossy file format, so paste targets get the smaller type). The `Clipboard` module's existing pasteboard poller records the entry in **Clipboard Image History** automatically — a **named, deliberate decision** inheriting its dedupe and history-cap rules (see *Hardening Notes*).
   - **Save Alongside / Save to Folder / Overwrite:** see *Output Naming & File Operations*.
5. **Shortcut & Catalog.**
   - Register the global shortcut via `HotKeyManager.shared` using key `"image_compressor.toggle"` (wired into `inAppConflictDescription` and `clearConflictingShortcuts`), and add a `ShortcutDescriptor` to `ShortcutCatalog.descriptors(in:)` **from day one** — `keyboard_shortcuts_hub` shipped in v1.6.5, so the Shortcuts Hub and `ShortcutRecorderView` must surface collisions and one-click **Assign Here** for this module on first release.
6. **Temp File Lifecycle.**
   - Session temp dirs (`toolbox-imgcomp-*`) use owner-only `0600` (images may be sensitive before metadata strip) and are swept on **launch** (`sweepStaleTempFiles()`, mirroring `QuickScreenshotModule` / `DropShelf`), on popover clear/close, in `stop()`, and in `AppDelegate.applicationWillTerminate(_:)`.
7. **Health Checks.**
   - Add a `HealthCheckItem` entry to `DeveloperHealthCheckRunner` reporting stale `toolbox-imgcomp-*` directories found by the launch sweep (informational at `> 0`) and warning if the live session cache exceeds `1 GB`.

### Output Naming & File Operations
- **Name:** `<originalBase><filenameSuffix>` + **the extension of the format actually encoded** (suffix default `-compressed`). The extension always tracks the output *format*, so `photo.png` → JPEG becomes `photo-compressed.jpg`; a `.webp` input under Keep Original becomes `photo-compressed.png` or `photo-compressed.jpg` matching the fallback actually chosen. Sanitize the base name of path characters.
- **Collision:** if the target exists, append `-2`, `-3`, … before the extension (`photo-compressed-2.jpg`) — never overwrite by accident; the row shows the resolved name.
- **Overwrite Originals (atomic, recoverable):**
  1. Resolve symlinks first (`URL.resolvingSymlinksInPath`); if the target differs from the dropped path, show the resolved path in the row.
  2. Verify the **parent directory is writable** (replacing a file needs directory write permission, not file permission); read-only directory → `Read-only folder` error badge, nothing touched.
  3. Encode to a temp file **inside the original's directory** (0600, same APFS volume) and verify it finalizes.
  4. If `trashBackupOnOverwrite` (default ON): `FileManager.default.trashItem` the original into the macOS Trash (user-recoverable), then `FileManager.default.replaceItemAt` the temp onto the original's path. If either step fails, restore the original from the Trash and move the temp away — a failed overwrite never corrupts or loses the original.
  5. **Format-change exception:** overwriting is only offered when the effective output format matches the input's real format. For a `.webp` (or other format-mismatched) input, the action degrades to **Save Alongside** with the mapped extension plus an explanatory badge — never rewrite `photo.webp` with PNG bytes.
- **Read-only originals** (file permissions) are irrelevant to `replaceItemAt` but are checked for the Save-Alongside path's write step; any `FileManager` failure surfaces as a per-item badge with the OS error summary.

### Configuration (`ImageCompressorConfig`)
```swift
enum ImageOutputFormat: String, Codable, CaseIterable, Sendable {
    case keepOriginal = "keep_original"
    case jpeg, png, heic, avif
}

enum ImageSizingMode: String, Codable, CaseIterable, Sendable {
    case noCap = "no_cap"
    case maxDimension = "max_dimension"
    case targetSize = "target_size"
}

enum ImageSaveBehavior: String, Codable, CaseIterable, Sendable {
    case saveAlongsideWithSuffix = "save_alongside"
    case copyToClipboard = "copy_to_clipboard"
    case saveToFolder = "save_to_folder"
    case overwriteOriginals = "overwrite_originals"
}

enum ImageOpaqueBackground: String, Codable, CaseIterable, Sendable {
    case white, black
}

struct ImageCompressorConfig: Codable, Equatable, Sendable {
    var enabled: Bool = false
    var shortcut: ShortcutSpec = ShortcutSpec(key: "i", modifiers: [.control, .option, .command])
    var defaultOutputFormat: ImageOutputFormat = .keepOriginal
    var compressionQuality: Double = 0.78
    var sizingMode: ImageSizingMode = .noCap
    var maxDimensionPixels: Int = 2048
    var targetSizeBytes: Int = 512 * 1024
    var stripMetadata: Bool = true
    var keepIPTCCopyright: Bool = false
    var jpegAlphaBackground: ImageOpaqueBackground = .white
    var saveBehavior: ImageSaveBehavior = .saveAlongsideWithSuffix
    var filenameSuffix: String = "-compressed"
    var defaultSaveDirectory: String = "~/Desktop"
    var trashBackupOnOverwrite: Bool = true
    var maxBatchItems: Int = 50
    var recursiveFolderDrop: Bool = false
    var closeAfterApply: Bool = true
    var showToast: Bool = true
}
```
- `ToolboxConfig`: add `var imageCompressor: ImageCompressorConfig = ImageCompressorConfig()` with lenient `decodeIfPresent` defaults (older configs with no new fields migrate seamlessly), bump `schemaVersion`, and append `"image_compressor"` to `GeneralConfig.defaultMenuBarModuleOrder`.

### Verification & Self-Tests
All engine tests run in `SelfTestRunner` with synthetic images generated via `CGImageDestination` (no fixtures on disk needed).
- **Metadata stripping:** synthetic `800 × 600` JPEG with embedded `{GPS}` + `{Exif}` (+ `{IPTC}`) processed with `stripMetadata: true` → re-read properties, assert `{GPS}`/`{Exif}` are `nil`; with `keepIPTCCopyright: true` → only the whitelisted title/copyright tags survive (location-bearing or custom IPTC tags are dropped) while GPS/Exif are still stripped.
- **Crop, resize & orientation:** exact crop pixel dimensions (crop applied *after* rotation), no-upscale when smaller than the cap, and portrait EXIF orientation `6` baking from `800 × 600` to upright `600 × 800` with output orientation `1`.
- **Format probe & fallbacks:** assert `public.jpeg` / `public.png` / `public.heic` are in the probed writable set and `org.webmproject.webp` is not; a WebP input under Keep Original encodes to `.png` (alpha source) / `.jpg` (opaque source) with a matching extension; a `bmp` input resolves via the probe (writable → `bmp`, else fallback) — the test must follow the probe, never a hardcoded assumption.
- **Alpha compositing:** PNG-with-alpha → JPEG output has no alpha channel and corner pixels equal `jpegAlphaBackground` (test both white and black).
- **16-bit & color:** 16-bit PNG source → valid 8-bit output + depth-conversion flag; CMYK JPEG/TIFF source → sRGB output + conversion flag.
- **Multi-frame:** multi-page TIFF, APNG, and GIF each yield frame 0 + frame-count flag.
- **Rejection & mismatch:** 0-byte file, 0×0 image, and a `.png`-named file containing JPEG bytes each behave correctly (per-item error / correct detected type, batch continues).
- **Naming & overwrite:** suffix + format-change extension mapping (`photo.png` → `photo-compressed.jpg`); collision produces `-2` then `-3`; overwrite round-trip → original bytes in Trash, new bytes at original path, temp file gone; a simulated failed `replaceItemAt` restores the original.
- **Regression guard:** same-format, no-crop, no-resize, no-strip input → output bytes identical to input + `Already optimized` (short-circuit — no decode/encode); the same input *with* `stripMetadata` and embedded GPS → fresh encode (guard must not fire).
- **HEIC round-trip:** encode a noisy `800 × 600` (with an alpha channel) at two qualities → decode both, assert dimensions, monotonic byte sizes, and alpha preservation.
- **Target size:** noisy image against a tight target → result ≤ target, or the smallest possible result with the not-met flag; PNG target runs the dimension search (quality stays irrelevant).
- **Batch runner:** 3-item batch with one mid-batch cancellation → in-flight item finishes, rest are `cancelled`, completed results intact; a `maxBatchItems` overflow rejects cleanly; preview cache invalidates on settings change.
- **Temp sweep:** pre-seed a stale `toolbox-imgcomp-<uuid>` dir → launch sweep removes it, keeps the live session dir.
- **Config:** full `ImageCompressorConfig` `Codable` round-trip + partial-JSON migration defaults.
- **Visual Snapshots (`SnapshotRunner`):** render `module_image_compressor.png`, `popover_image_compressor_batch.png`, and `popover_image_compressor_crop.png`.

### Edge Cases & Pitfalls
- **16-bit PNG / 16-bit HEIC** (Photoshop, RAW-converted): down-convert to 8-bit and always badge it — never silently drop depth.
- **CMYK / ICC-profiled images:** conversion to sRGB is lossy and must be reported; wide-gamut RGB is preserved when the encoder allows it.
- **Multi-page TIFF, APNG, GIF, multi-frame HEIC:** frame-0-only with an explicit badge; APNG is a real macOS decode type (not an exotic one) and must be in the frame-check list.
- **0-byte / 0×0 / corrupted inputs:** per-item error badge, batch continues, never a thrown error that kills the run.
- **Extension/content mismatch:** always sniff decoded data; the UI states the detected type.
- **Batch memory:** sequential processing + 100 MP per-item cap + downsampled thumbnails bound memory per *item*, not per *batch*.
- **Cancellation mid-batch:** finish-in-flight, then stop (see Batch Runner) — never half-written outputs.
- **Stale temp files after a crash:** launch sweep + 0600 (images may predate metadata stripping).
- **Symlinked / read-only originals:** resolved and validated before overwrite (see *Output Naming & File Operations*).
- **HEIC encoder quirks:** `compressionQuality` maps linearly onto `kCGImageDestinationLossyCompressionQuality`; HEIF's perceptual response is non-linear — the slider is a dial, not a guarantee (see *Hardening Notes*).
- **Quality slider on PNG output:** PNG encoding is lossless — the slider is disabled (labeled), never silently ignored; target-size mode on PNG works through dimension search instead.
- **Paste/drop dedup:** content hash for pasted data, resolved-URL for files, so the same image arriving twice never double-processes.
- **Zero permissions:** no TCC at all — dropped/read files are user-provided, and the app is unsandboxed; this module must never request Accessibility, Screen Recording, or any prompt.

### Hardening Notes & Open Decisions
*Surfaced by plan review (spec v2). Ratified items are closed decisions baked into the design above; open items are deliberate deferrals with a stated direction.*

**ImageIO format writability (ratified)**
- WebP is **decode-only** in ImageIO: `CGImageDestination` ships no WebP encoder (confirmed: every built-in converter — Preview, Finder Quick Action, `sips`, Shortcuts — reads WebP and none can write it). WebP input under Keep Original falls back to PNG/JPEG by alpha presence, with the output extension matching the fallback actually written.
- The writable set is **OS-version dependent** (macOS 26 exposes 22 types, including BMP and AVIF; older releases differ). The spec therefore **assumes nothing**: the engine snapshots `CGImageDestinationCopyTypeIdentifiers()` at init and every "Keep Original" / output-picker decision is derived from it. BMP and GIF are *inputs*; they are writable only where the probe says so.
- AVIF is an output option **only** when probed writable — no OS-version branches in code. If a hand-edited config retains `defaultOutputFormat = .avif` on an OS that cannot write it, the engine probes at init and falls back to the default format with a badge rather than failing the batch.

**Pipeline order & "Already optimized" guard (ratified)**
- Canonical order is fixed: sniff → reject → frame check → decode → EXIF bake → rotate/flip → crop → sizing → strip → color space → bit depth → alpha composite → encode. Rotation and crop compose as *operations on the current pixels* (rotate first, then crop the rotated image) so the rect always means what the user sees.
- The guard fires in two layers: **(a)** a true no-op is detected before any decode (same format, no crop/rotate/flip, no resize, no strip requested) and the original bytes are reused verbatim — no decode/encode; **(b)** after the encode, if the result is larger than the original, the original is reused. It must never suppress a strip the user asked for, and never apply across a format change.

**JPEG alpha & WebP fallback (ratified)**
- *Every* path that produces JPEG bytes composites alpha onto the opaque background first (mirroring Quick Screenshot's "PNG→JPEG drops alpha — composite onto an opaque background first"). This includes the WebP and APNG keep-original fallbacks, which is why the v1 spec's WebP-only note was insufficient.

**Overwrite Originals, naming & Trash backup (ratified)**
- Overwrite is a first-class, configurable behavior: `ImageSaveBehavior.overwriteOriginals` + `trashBackupOnOverwrite` (default ON) in the config schema — the v1 flow promised it without configuring it.
- Naming is fully specified: suffix + output-format extension (format changes change the extension), `-N` collision suffixes, symlink resolution, parent-dir write check, same-directory temp + `replaceItemAt`, Trash backup with failure-restore.
- The v1 self-test list had no coverage of any of this; the expanded list above tests each of: suffix collision, extension mapping, atomic overwrite, and trash backup.

**Batch scale, cancellation, temp files (ratified)**
- Sequential single-flight processing bounds peak memory to one image; `maxBatchItems` (default 50) bounds the rest. Cancellation = finish the in-flight encode, mark the remainder `cancelled`, keep completed results. Preview encodes are 0600 temp files with launch/clear/stop/terminate sweeps — the stale-after-crash case the v1 spec never mentioned.

**Clipboard Image History flow (ratified)**
- Compressed images copied via `⌘ C` **do** land in Clipboard Image History: the `Clipboard` module already polls `NSPasteboard.general.changeCount` and records image data (`ClipboardImageStore.saveImage`), so writing TIFF+PNG to the pasteboard is picked up with **zero new code**. This is a named, documented decision (Quick Screenshot precedent); its dedupe and history-cap behavior is inherited deliberately, not by accident.
- Follow-up (not v1): a **Compress & Copy** action on Clipboard Image History items, routed through this module's engine — tracked as a pending enhancement in the roadmap.

**16-bit & color space policy (open — direction set)**
- v1 standardizes on **8-bit output everywhere** and badges every depth conversion; whether ImageIO's HEIF encoder preserves 16-bit depth is unverified and is not relied on in v1. Preserving 16-bit HEIC/EXR-class depth is a deliberate follow-up.
- CMYK → sRGB conversion is reported but not avoided (the ImageIO encoders we use are RGB; there is no CMYK JPEG route worth shipping).

**Key vs non-activating panel (ratified, with fallback)**
- The popover is a `.nonactivatingPanel` with `canBecomeKey = true`: it receives `⌘ V`, `Return`, `Esc`, arrows, and `⌘ Z` without activating Toolbox. This is deliberately *different* from Quick Screenshot's editor, which is a key/activating `NSWindow` — do not copy-paste either pattern the wrong way.
- `Choose Files…` temporarily activates the app for `NSOpenPanel` — the single documented exception, and it is an explicit user action.
- If field use shows drag/paste focus friction in a key non-activating panel, the fallback is a Quick-Screenshot-style key/activating crop *window* (Phase 3) while batch mode keeps the non-activating panel.

**Popover snapshots (ratified)**
- v1 named only `module_image_compressor.png`; the repo convention (Drop Shelf) is module **+ popover** snapshots. v2 requires `popover_image_compressor_batch.png` and `popover_image_compressor_crop.png` as well.

### Phased Rollout
Each phase is independently shippable and testable; self-tests land with their phase.
1. **Phase 1 — Engine (`ImageProcessingEngine`):** decode/sniff/reject, writability probe, Keep-Original table, orientation bake, strip/IPTC, resize + target-size search, alpha compositing, color/depth handling, "Already optimized" guard. All engine self-tests from the list above. No UI.
2. **Phase 2 — Batch Compress popover:** key non-activating panel, drop host view, paste + dedup, `Choose Files…`, live rows/summary with preview cache, batch runner (sequential/cap/cancellation), outputs: Copy / Save Alongside / Save to Folder, batch apply + result reporting, `module` + `popover_image_compressor_batch` snapshots.
3. **Phase 3 — Quick Crop & Rotate:** crop canvas, extended aspect presets + custom, rotate/flip semantics, undo/redo/reset, keyboard map, live output readout, `popover_image_compressor_crop` snapshot.
4. **Phase 4 — Overwrite & integration:** Overwrite Originals (atomic + Trash backup + symlink/read-only handling), Clipboard Image History auto-flow + follow-up tracking, `ShortcutCatalog` descriptor, Drop Shelf "Optimize Images" hand-off, temp-file sweep + `DeveloperHealthChecks` entry, full snapshot set, changelog + release.
