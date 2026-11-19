# Build and Export

## Scope

This system covers Godot project configuration, export products, feature-tag behavior, export plugins, web packaging, and release automation.

## Authoritative sources

- `project.godot`: project features and feature-specific boot scenes.
- `export_presets.cfg`: export presets, filters, and custom features.
- `addons/`: export-time transforms and manifests.
- `.github/workflows/*.yml.disabled`: inactive reference templates; run release validation locally.

## Working constraints

- A build target is a product contract. Changes to feature tags, filters, boot scenes, or export plugins require checking the relevant target end-to-end.
- Do not infer physical source isolation from a runtime-disabled layer; autoloads and script references can still couple build contents.
- Keep measured size/performance claims dated and tied to a build method or commit.
- Local all-target rebuilds export Android presets with `--export-debug`; this uses
  the development signing path and does not require the release keystore. Use
  `--export-release` for Android only in a release-signing environment with its
  keystore configured. Desktop and Web rebuilds continue to use release exports.
- Advance releases with `python3 tools/increment_build.py`, optionally passing an
  explicit `X.Y.Z-Suffix`. It synchronizes platform metadata and Android version
  codes, and rebuilds installed native Iconic Elements targets automatically. `--sync-native` repairs the current version without bumping it; see [ADR 0106](../architecture/decisions/0106-build-bump-native-rebuilds.md).

## Read when

Changing export presets, `BuildProfile`, build feature tags, asset stripping/manifests, web packaging, or release CI.

## Current detailed references

- [retroarch.md](retroarch.md) — Icons Mini 2D Linux x86-64 RetroArch core and Steam Deck packaging.

- [Icons TCG native builds](build/icons-tcg.md)
- [Icons TCG web build](build/web.md)

## Icons Mini launcher

`project.godot` boots `icons_mini/scenes/mini_main.tscn` for the `icons_mini` feature,
including the Icons Mini Android presets. The full title's Mini-Games column also exposes
**Icons Mini (Android)** for layout testing. In a full build its Back action returns to the
title; in an Icons Mini product Exit confirms quitting.

The launcher shows three square shortcode tiles, with a gold glow around the selected
center tile. Arrows, Q/E, Left/Right and horizontal touch swipes advance one game. Clicking
a neighbor selects it; clicking the center or green Play launches it. The game's exit
returns to the launcher. Each tile has a 2D/3D tag. The selected game title is largest,
followed by Play; progress text is smaller and Mods/Back use preview-sized text. Shortcodes
and live progress descriptions come from the same plugin metadata as CyberGIRL's Mini
Games tab, with per-game achievement counts. `BuildProfile` filters unavailable games;
the retained two-game 2D preset wraps the other game into both neighboring slots.
The default native Icons Mini build includes all five core games and Iconic
Elements. Use the [unified presets](build/icons-mini-android.md) for local builds.

`tools/verify_menu_standards.tscn` checks menu colors, carousel navigation, progress labels,
profile action geometry and historic match captions. `-- --no-mods --capture` can render
representative desktop, portrait and landscape layouts with disposable profile data. These
source checks do not certify an exported APK or Android touch hardware.

The 3D-capable Icons Mini image/model manifest follows the target's season features and actual preset
exclusion globs, in addition to the fixed product exclusions owned by `BuildProfile`. This keeps
S25 art, Empire models, shared card rigs and terrain discoverable without listing stripped later
seasons or overworld asset roots. The existing `asset_manifest` selector checks all current TCG and
3D-capable Icons Mini presets from source scans. The legacy 2D preset keeps its existing
manifest behavior.
Packed manifests and referenced imports still require inspection in the actual exported product.

- [Icons Mini Android local update builds](build/icons-mini-android.md) — version,
  signing identity, isolated export, and the Godot 4.7.2 packaging repair.

Full Empire acceptance uses the ordinary Mini3D product plus a separately instrumented
full-product sibling, following [ADR 0196](../architecture/decisions/0196-empire-product-export-acceptance.md).
`tools/verify_empire_product_export.py prepare` instruments a plain disposable copy;
it records the import/export commands without running them. After exporting both
products, `verify` checks production script equality, manifests, the real launcher/Play
route and restart fixtures with disposable profiles. Source probes and Android package
inspection remain separate from compiled Linux execution and physical-device acceptance.
