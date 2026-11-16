# Icons TCG builds

## Sources and product selection

[`project.godot`](../../../project.godot) selects `icons_tcg/scenes/tcg_main.tscn` for `tcg_only`. [`export_presets.cfg`](../../../export_presets.cfg) defines Linux, Windows, Android, and Web TCG presets. The existence of a preset does not establish current download availability or platform testing.

[`BuildProfile`](../../../shared/util/build_profile.gd) owns runtime product/capability checks. `--tcg-only` selects standalone behavior from source; the full-project menu redirects to the TCG scene. Exported products use the feature-specific boot setting. `--seasons=s25` narrows a source run's content ceiling.

```sh
godot --headless --editor --path . --quit
godot --path . -- --tcg-only --seasons=s25
```

Use the editor version in [`.godot-version`](../../../.godot-version) and matching custom export templates. The validator checks the editor's version and source revision against template manifests; a successful local run with a different cached template is not equivalent.

## Content and dependency boundaries

TCG presets currently declare `tcg_only,season_s25`; Web also declares `lowres_art`. Availability combines build inclusion, release gates, and profile progression. [`BuildProfile.shipped_seasons()`](../../../shared/util/build_profile.gd) uses explicit tags or CLI overrides; an untagged source/tool run defaults to all season slugs. A source-only season test does not verify export stripping.

Linux and Windows full/TCG desktop exports, the ARM64 Icons TCG Android export, and the supported
Icons Mini 2D Linux, Windows, and ARM64 Android exports bundle Iconic Elements. Its mod resources
live in the pack, while
[`IconicElementsNativeExporter`](../../../addons/iconic_elements_export/iconic_elements_export_plugin.gd)
copies the matching native Original engine beside desktop executables or into the APK ABI directory.
The native source directory remains under `.gdignore`, so opening the general project does not
register the extension globally. The supported Icons Mini 2D product also enables bundled mod-pack
loading so the pack is discoverable at runtime. Web, macOS, Icons Mini 3D, and RetroArch do not ship
the mod until a matching native engine is implemented and exercised. See
[ADR 0037](../../architecture/decisions/0037-iconic-elements-desktop-packaging.md) and
[ADR 0038](../../architecture/decisions/0038-iconic-elements-android-packaging.md).

Mini3D exports retain source-only recovery provenance and omit unused Elements native/private payloads. Android Mini3D alone opts into `mobile_art`: native-resolution 768px/q0.85 exported card art, with original PNGs, concept art, UI and 3D materials preserved. Web retains its existing `lowres_art` rules. See [ADR 0199](../../architecture/decisions/0199-mini3d-mobile-export-boundaries.md) and the [measured Android audit](../../audit/2026-11-16-mini3d-android-size.md). Validate the actual standalone APK with `tools/verify_mini3d_android.py --apk <apk> --source <exact-staged-source> --output <report>`; `--baseline <stock-apk>` additionally checks unchanged game identities, compiled owners and authored 3D/concept imports. Android SDK signature/alignment and physical device checks are separate.

The presets exclude assets and content by path, and export plugins prepare resources/manifests. Keep these mechanisms aligned:

- [`TCGOnlyStripExportPlugin`](../../../addons/tcg_only_strip/tcg_only_strip_export_plugin.gd) duplicates card definitions and clears `model_scene` for TCG and Icons Mini 2D exports. Source `.tres` files remain unchanged. Excluding referenced models without clearing the resource references can break card loads.
- [`addons/card_manifest/`](../../../addons/card_manifest/) supplies exported discovery information. Runtime discovery cannot assume a source-directory scan behaves the same in an exported pack.
- [`addons/asset_manifest/`](../../../addons/asset_manifest/) filters the generic image/model catalogue for TCG using the target season features and the active preset's exclusion globs. Card/concept manifests share the same feature-to-season resolver. Only the generated export payload changes; source assets remain untouched. The `asset_manifest` contract checks actual preset filtering; inspect the packed manifest and its referenced resources after exporting.
- The full autoload registration remains shared. Product gates do not imply that `ff27/` or sibling-game source can simply be deleted.
- Custom no-3D templates require guards **before** loading scripts that name unavailable engine classes. See `BuildProfile.has_3d()` and the dynamic-load seams in shared services.

Build rules may hide unavailable content, but must not discard unrelated saved state. See [cards and season boundaries](../data-spine/cards-seasons-and-mods.md).

## Native exports

Linux and Windows release presets reference custom templates under `build/templates/`. [`tools/build_no3d_templates.sh`](../../../tools/build_no3d_templates.sh) builds them; inspect its toolchain/version parameters before running it. Android uses its own preset and SDK/template requirements. Read the actual preset's permissions and output path rather than copying historical instructions. Local Android rebuilds use `--export-debug` so the development keystore signs the APK; reserve `--export-release` for a release-signing environment with its keystore configured. This applies to the Icons TCG and both Icons Mini Android presets.

The native and Web builders default to `.godot-version` and write template manifests with engine revision and binary/build-script hashes. Rebuild after changing either the pin or the builder. Web additionally requires the engine release's Emscripten version and the matching thread configuration.

Once the required templates and imports exist:

```sh
mkdir -p build/iconstcg
godot --headless --path . --export-release "Icons TCG — Linux"
godot --headless --path . --export-release "Icons TCG — Windows"
```

Build the two native mod libraries before exporting or staging a clean release:

```sh
python3 mods/iconic_elements/native/build_native.py --test
rustup target add x86_64-pc-windows-gnu
python3 mods/iconic_elements/native/build_native.py --target x86_64-pc-windows-gnu
rustup target add aarch64-linux-android
ANDROID_NDK_HOME=/path/to/ndk python3 mods/iconic_elements/native/build_native.py --target aarch64-linux-android
```

The native builder reads `Constants.BUILD_VERSION` and compiles it into the
Elements rules metadata. Every application version bump therefore requires
rebuilding all three supported native libraries before recutting products that
bundle the mod. The builder rejects a mismatched mod manifest, and the export
plugin rejects stale native build metadata or bytes for the selected platform.

Advance the shared release identity with `python3 tools/increment_build.py`. With
no argument it increments the final numeric build component and preserves the
suffix; pass an explicit version to select another release. The script updates
the shared constant, mod manifest, versioned export paths, desktop platform
versions, Android version names and monotonically increasing Android version
codes. It rebuilds recorded native targets, preserving their build profiles, and fails if any target cannot compile. `--sync-native` retries native builds for the current release. Binaries are never relabeled; see [ADR 0106](../../architecture/decisions/0106-build-bump-native-rebuilds.md).

The output names and paths are owned by the presets; desktop outputs use platform-specific directories because the native mod library lives beside the executable. The runtime version is `Constants.BUILD_VERSION`. Reconcile those fields when releasing. Generated build output stays outside source control and should have `.gdignore` protection against project import.

## Clean TCG validation

The reproducible path uses a separate tree, not the existing editor import cache:

```sh
tools/build_no3d_templates.sh
tools/build_web_template.sh
python3 tools/prepare_tcg_release_source.py --output /absolute/new/tcg-source
python3 tools/validate_tcg_release.py \
  --project /absolute/new/tcg-source --godot godot \
  --output /absolute/new/tcg-evidence --exports linux windows web
```

[`prepare_tcg_release_source.py`](../../../tools/prepare_tcg_release_source.py) copies Git-visible source, built templates, and the ignored Linux, Windows, and Android Iconic Elements native payload. It fails if any required native library is absent. It omits only the five 3D asset roots explicitly excluded by every TCG preset and clears model references only in copied card resources. Original card data is unchanged. The preparation manifest identifies the exact original/staged bytes. This avoids importing unused 3D assets whose textures are absent from the full-project checkout; it does not suppress import errors. See [ADR 0015](../../architecture/decisions/0015-tcg-release-validation.md).

[`validate_tcg_release.py`](../../../tools/validate_tcg_release.py) requires an empty import cache by default, isolates user profiles, checks every focused contract and canonical documentation, then exports and packages the selected targets. Desktop validation inspects the PCK and external library before packaging, and fails if Iconic Elements is incomplete. It also fails on engine/script errors, missing completion markers, mismatched templates or source changes. Evidence includes commands, logs and artifact hashes. `--allow-existing-import-cache` explicitly labels a diagnostic incremental run; omit `--exports` for validation without packaging.

## Release boundary

Before distributing a target, check its actual boot scene, included card seasons, card/model/art resolution, profile persistence, relevant menu capability gates, and in-game licenses/notices. Native LAN needs real host/guest testing on the target network/platform. Browser behavior has [separate constraints](web.md).

The [inactive release template](../../../.github/workflows/release.yml.disabled)
retains the former build sequence as reference. It does not run on tags, pushes or
manual dispatch. Run validation and packaging locally before committing release
changes; publishing remains a separate authorized action. Android requires its
SDK/device checks. See [ADR 0197](../../architecture/decisions/0197-local-only-verification.md).

Locally run [`smoke_tcg_export.py`](../../../tools/smoke_tcg_export.py) against the packaged Linux executable with a fresh home/profile, Xvfb and software OpenGL. It observes TCG scene/menu-audio loading, sends `WM_DELETE_WINDOW` to that process's window, and checks the complete exit/error log. This covers graphical startup and production window-close shutdown, not visual quality or packaged gameplay/persistence. It requires Xvfb, libX11 and Mesa. Shipping templates retain Godot's disabled external-script/path overrides; source gameplay and persistence fixtures do not establish those same behaviors in an exported artifact.

Use [TCG verification](../../games/icons-tcg/verification.md) for engine checks. Record exported-artifact results separately: parser/headless source checks do not validate custom templates, export filters, notices in the pack, or graphics/platform behavior. Build sizes and minimum-hardware claims require dated measurements of the actual target.


## Mini3D texture payload sharing

Android Mini3D explicitly enables `texture_dedup`; the default Linux and other product presets do not. The export plugin retains original source paths/UIDs and internal ResourceLoader aliases while sharing only identical target CTEX bytes. See [ADR0200](../../architecture/decisions/0200-mini3d-export-texture-deduplication.md) and the [code16 acceptance report](../../audit/2026-11-16-mini3d-deduplication-release.md). Run the `texture_dedup` selector with isolated profiles and validate the actual APK with `tools/verify_mini3d_android.py`, including a prior APK baseline. The verifier checks alias payloads and sparse-directory integrity.

`tools/repack_android_textures.py <unsigned.apk> <new-candidate.apk> --report <json>` is a separate optional ETC2 ZIP compression experiment. It rejects signed inputs and existing outputs, preserves every resource byte and leaves native libraries untouched. Run SDK repair, ZIP alignment and signing after this step; verify ELF segment alignment independently. Compression is not enabled in the published code16 default pending physical Android loading/seek/frame and memory acceptance.
