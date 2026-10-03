# Icons TCG web build

The `Icons TCG — Web` preset in [`export_presets.cfg`](../../../export_presets.cfg) selects `tcg_only,season_s25,lowres_art`, uses a custom template, and enables thread support. See [shared TCG build constraints](icons-tcg.md) before changing its resource filters or engine features.

## Runtime differences

[`BuildProfile`](../../../shared/util/build_profile.gd) disables LAN multiplayer, the Mods menu, and application quit controls on Web. Native ENet discovery/join workflows are not browser features. [`TCGMainController`](../../../icons_tcg/scripts/tcg_main_controller.gd) uses dynamic loads for excluded multiplayer screens; avoid restoring hard class references that force those scripts into browser builds.

Campaign, Quickplay, and their dependent deck/profile interfaces still use the production engine. Browser storage, audio activation, rendering, and input need browser testing; native headless checks do not verify them.

## Template and package

[`tools/build_web_template.sh`](../../../tools/build_web_template.sh) builds the custom template in `build/templates/`. It uses the engine pin in [`.godot-version`](../../../.godot-version) and the corresponding engine source’s Emscripten version. The template manifest records source revision, builder hash and binary hash. Inspect selected module flags before changing the build. Preset thread support and the template's thread configuration must agree. Keep required text, compression, archive, and referenced engine modules; eliminating a module can break script parsing even when a feature is hidden.

With a compatible template and imported assets, [`tools/build_web.sh`](../../../tools/build_web.sh) exports and packages locally:

```sh
tools/build_web.sh
```

The script replaces its generated `build/iconstcg_web/` and `build/iconstcg_web_dist/` outputs. It reads `Constants.BUILD_VERSION`, copies the export under `v/<version>/`, and installs [`deploy/web/_headers`](../../../deploy/web/_headers) and the version redirect. Its current local guards reject files at or above 25 MiB and deployments above 20,000 files; these are implemented packaging limits, not a claim that an external hosting provider's current policy was verified by this audit.

`--deploy` is a separate publishing action. Local export/verification does not require it.

The [clean TCG validation workflow](icons-tcg.md#clean-tcg-validation) runs this packaging step after importing a fresh staged source tree and passing the focused contracts. CI uploads the package and validation evidence for review; publishing remains separate.

## Checks before release

- Verify actual pack contents and stripped season/model dependencies, including card and concept-art manifests.
- Serve the package with its intended headers. The threaded preset relies on cross-origin isolation; validate the resulting browser context and console.
- Exercise first launch, an actual match, save/reload, audio after interaction, touch/keyboard input, and profile/deck persistence.
- Verify versioned cache behavior with an existing browser profile, not just a fresh tab.
- Measure delivered files and startup on the intended browser/device; historical size and performance tables are not current guarantees.

No browser or hosted deployment pass is implied by a passing [engine contract suite](../../games/icons-tcg/verification.md).
