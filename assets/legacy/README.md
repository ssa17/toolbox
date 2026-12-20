# Toolbox Icon History

Legacy app icons kept as a visual record of how Toolbox's brand evolved. The current app icon ships from [`assets/AppIcon.png`](../AppIcon.png).

## Timeline

| Icon | Name | Era | Notes |
| --- | --- | --- | --- |
| <img src="AppIcon-Classic-Bento.png" width="96" alt="Classic Bento app icon"> | Classic Bento | Through v1.6.17 | Dark graphite tile with three rounded modules (two white, one blue) above a wide white bar. The original minimal utility mark. |
| <img src="../AppIcon.png" width="96" alt="Fused Gear app icon"> | Fused Gear | Current, introduced after v1.6.17 | TOYO red enamel tile, machined obsidian gear, warm cream aperture, and a fused spanner with a recessed red inlay. Built to stand out in a dark Dock and scale down to menu bar and 16px sizes. |

## Archive notes

- `AppIcon-Classic-Bento.png` is the 1024x1024 icon used by releases through `v1.6.17`.
- The same classic icon is preserved in git history at tag `v1.6.17`, so it can always be recovered with `git show v1.6.17:assets/AppIcon.png`.
- The current icon is also available as `AppIcon.icns` in built app bundles, generated from `assets/AppIcon.png` by `scripts/build-app.sh`.
- When the icon changes again, add the outgoing icon here and append a new row to the timeline, using the last release that shipped it.
