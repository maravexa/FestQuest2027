# Standalone Icons TCG Build

One project, two shipping products.

| Product | Boots into | Contains | Export presets |
|---|---|---|---|
| **FestQuest 2027** | `ff27/scenes/main_menu.tscn` | Everything: FQ meta layer, VR RPG overworlds, the CyberGIRL, all five mini-games | "Windows Desktop", "Linux", "macOS" |
| **Icons TCG** | `icons_tcg/scenes/tcg_main.tscn` | The Icons & Minions card game alone | "Icons TCG — Linux", "Icons TCG — Windows" |

The standalone is meant to be released on its own now, and to be liftable into other projects
later. Nothing in `icons_tcg/` references another layer's scenes, which is what makes this possible.

## The switch: one custom feature tag

The standalone presets declare `custom_features="tcg_only"`. Everything downstream keys off that
one tag, in exactly two ways.

**1. Project settings, via Godot's feature-tag overrides** (`project.godot`):

```ini
config/name="FestQuest 2027"
config/name.tcg_only="Icons TCG"
run/main_scene="res://ff27/scenes/main_menu.tscn"
run/main_scene.tcg_only="res://icons_tcg/scenes/tcg_main.tscn"
```

Godot applies these before the main scene is read, so the standalone boots straight to the TCG
title screen — no boot-redirect shim, no extra frame.

**2. Runtime predicates, via `BuildProfile`** (`shared/util/build_profile.gd`). Every behavioural
difference goes through it. **Call the predicates, never `OS.has_feature("tcg_only")` directly** —
that is what keeps the whole product split greppable from one file.

| Predicate | Used by |
|---|---|
| `is_tcg_only()` / `is_full_build()` | the general question |
| `has_3d()` | is Node3D in this binary at all — see "The custom engine template" |
| `has_layer_stack()` | is there a CyberGIRL / overworld above this screen |
| `allow_save_to_core()` | the dev-tool editors' commit-to-`res://` button |
| `allow_builtin_modpacks()` | whether `res://mods/` loads |
| `is_game_available(game_id)` | per-mini-game scoping (both id spellings — `icons_tcg` and `icons_and_minions`) |

### Testing the standalone without exporting

Run with `--tcg-only` (`godot --tcg-only`, or Project Settings → Run). That flips every predicate.

The *setting* override is still export-only — an editor run has no `tcg_only` feature tag, so
`run/main_scene` stays the FestQuest title screen. `MainMenu._ready()` closes that gap: when
`BuildProfile.is_tcg_only()` it immediately hands off to `tcg_main.tscn` instead of building its UI,
so a `--tcg-only` run lands on the same Icons & Minions menu the exported build boots into. That
redirect is a **development affordance only** — an exported standalone never reaches `MainMenu`,
because the feature-tag override has already made `tcg_main.tscn` the boot scene.

## What the standalone drops, and where

| Removed | Mechanism |
|---|---|
| Icons TD / Empire Icon / Icon Arena / Icon Brawl | `PluginLoader._register_first_party_plugins` filters `_FIRST_PARTY_PLUGINS` by `is_game_available` — the single place plugins enter the runtime |
| The CyberGIRL host | Never opened: the TCG title screen IS the root scene. `TCGMainController._on_back_pressed` quits instead of calling `GameLayerMgr.pop_layer()` |
| "Save to Core" buttons | `MenuStyle.style_save_to_core_button` hides the button (covers the Map / Faction / Cutscene editors); the Card Editor and Theme Editor build their own and check `allow_save_to_core()` directly |
| The bundled modpack | `ModLoader.load_all_mods` skips `res://mods/`, which is also stripped from the export. User packs in `user://mods/` still load |
| Other games' achievements | `AchievementMgr.get_roster` / `get_game_order` / `get_total_count` / `get_unlocked_count` / `check_all` / `unlock_all` all scope to shipped games. The Achievements tab then drops its filter bar and per-row badges (`ProfileAchievementsPanel._is_multi_game`) |
| Other games' theme contexts | `UIThemeMgr.get_context_ids` returns `TCG_ONLY_CONTEXTS` |
| Other games' settings entries | `MiniGameSettings.get_games` |

**Stored state is never filtered — only what is shown.** A save or settings file written by the
full game round-trips through the standalone without losing the unlocks, themes, or bindings it
holds for mini-games the standalone doesn't ship. That is why `CONTEXTS`, `GAMES`, `ROSTER`, and
the `_unlocked` set all stay whole and the scoping happens in the *query*.

## Autoloads are NOT trimmed — and can't be

Godot does not honour feature-tag overrides in the `[autoload]` section. An `autoload/Foo.tcg_only`
key registers a **second** autoload literally named `Foo_tcg_only`, and an empty value fails to
instantiate with "can't load from path". Verified against 4.7.1.

So the standalone keeps the full autoload list. This is fine: they are a few hundred KB of scripts
that idle at zero cost when their layer never loads, and none of them `preload()` a heavy resource.
Weight is shed through the export presets' `exclude_filter` instead.

## Which seasons a build ships

`tcg_only` decides which *layers* are in the product. A second, independent axis decides which
*seasons* are: `season_s25`, `season_s26`, `season_s27` custom feature tags, additive, one per
season the preset carries.

```ini
custom_features="tcg_only,season_s25"             # Icons TCG micro build — S25 only
custom_features="tcg_only,season_s25,season_s26"  # its next release
custom_features="season_s25,season_s26"           # full FestQuest — S25 + S26, S27 stripped
```

**No season tag at all means every season.** Nothing declares that today — all five presets name
their seasons — but it is what keeps editor runs, `--script` tools and an untagged `--export-pack`
behaving as if the gate did not exist.

That default is also why **S27 is still fully available in the editor**. Custom features exist only
in an exported binary, so authoring and balance-testing Season 27 is unaffected by it being stripped
from every shipping preset; `--seasons=s25,s26` is how you simulate a shipping build when you want
to. Re-adding S27 later is one tag plus one shorter `exclude_filter` per preset.

`BuildProfile.shipped_seasons()` / `ships_season(season)` is the runtime side; it resolves once per
process. Test a narrower set from the editor with **`--seasons=s25`** (or `--seasons=s25,s26`) — the
season equivalent of `--tcg-only`, and the only way to check the gate without a real export, since
the feature tags themselves only exist in an exported binary.

### Three axes, and the order they apply in

A season is visible only when all three agree, outermost first:

| Axis | Owner | Question |
|---|---|---|
| **Build** | `BuildProfile.ships_season` | Are the cards, art and decks in this binary at all? |
| **Release** | `Constants.S26_RELEASED` | Is the season finished enough to advertise? |
| **Profile** | `StatsMgr` campaign flags | Has this save earned it? |

They are deliberately separate. The build axis is packaging, the release flag is content-readiness,
the profile is progress — and because the build axis is checked first inside
`StatsMgr.is_season_unlocked()`, **no cheat can open a season whose content was never exported**.
`/vampirates26` says so explicitly rather than setting a flag that does nothing.

`is_season_unlocked()` remains THE read boundary, so gating it there is what makes the guild rows,
the card browser's per-season filter sections, quickplay and the shop all correct for free. Only the
places that bypass it with hardcoded paths needed their own filter:

| Site | What it gates |
|---|---|
| `addons/card_manifest` | which season folders enter the card / concept-art manifests |
| `CardDatabase._scan_directory` | the editor's live card scan (so `--seasons=` matches an export) |
| `CardDatabase._default_texture_path` / `_theme_texture_path` | which season art folders are probed |
| `ConceptArtLibrary.shipped_season_folders()` | which gallery tabs exist |
| `DeckBuilderController.shipped_deck_dirs()` | which deck groups the Deck Editor lists |
| `CampaignMainController._compute_visible_seasons` | which bounty-board pages exist |

**The feature tag and the `exclude_filter` must move together**, the same way the strip plugin and
its filter do. The tag alone leaves the content in the pack and merely hides it; the filter alone
strips the files while the manifest still names them, and `CardDatabase` logs one failed load per
missing card. Adding a season to a build means editing both lines of the preset.

### Verifying a season gate

`godot --headless --script tools/season_probe.gd --seasons=s25` prints what `BuildProfile`,
`CardDatabase`, `StatsMgr`, `ConceptArtLibrary` and the deck-dir table each resolved to. Expected
for S25-only: 196 cards (+3 mod cards in a dev tree), `get_unlocked_seasons` = `[0]`, one gallery
folder, 6 of 12 deck dirs. The export log is the other half — watch for:

```
[CardManifest] Shipping seasons: s25
[CardManifest] Injected 196 card paths into res://shared/data/cards/card_manifest.json
```

Expected counts by preset: **196** for the S25 micro build, **447** for full FestQuest (S25+S26),
489 only for an untagged export. A count of 489 on a tagged preset means the tag did not reach the
plugin.

> **A cold export cache prints parse errors that are not real.** Changing `custom_features` changes
> the export configuration hash, so Godot regenerates `.godot/exported/<hash>/` from scratch and can
> log `Failed to load script … "Parse error"` for a handful of scripts while it does. Re-export
> without changing anything: on the warm cache the count is zero and the pack from the first run was
> already correct. Verify by content, not by that log line — check the manifest count and, if in
> doubt, that the scripts are present in the pack.

## The custom engine template

The standalone does **not** ship on a stock Godot template. It ships on one compiled with
`disable_3d=yes`, because the engine, not the content, was the biggest thing in the box:

| | Stock | `disable_3d` | Saved |
|---|---:|---:|---:|
| `linux_release.x86_64` | 70.1 MiB | **41.1 MiB** | 29.0 MiB |
| `windows_release_x86_64.exe` | 104.2 MiB | **43.9 MiB** | 60.3 MiB |

Measured end to end, the shipped Linux binary went **110.9 MiB → 82.0 MiB** with no change to the
pack. The Windows one lands at 84.7 MiB.

Build them with `tools/build_no3d_templates.sh` (~10 minutes on 12 cores). Output goes to
`build/templates/`, which is git-ignored and is exactly where both standalone presets'
`custom_template/release` points — relative to the project, so the path is machine-independent.
**The templates are a build prerequisite, like the strip plugin: without them the standalone
presets fail to export.** The full FestQuest presets are untouched and keep using stock templates,
which they must — that build is a 3D game.

### The rule this imposes on the code

In a `disable_3d` binary the class `Node3D` and everything under it does not exist, and **GDScript
resolves class names at PARSE time**. One `var x: CharacterBody3D` inside an autoload therefore
takes the whole boot down — not the feature, the boot.

So any script an autoload or the Icons TCG boot path can reach must not *name* a 3D class. Where
such a seam is genuinely needed, it goes through a run-time `load()` of a path string, guarded by
`BuildProfile.has_3d()` where the call is optional:

```gdscript
const MAP_CONTEXT_PATH: String = "res://ff27/scripts/map_context.gd"
static var _map_context_script: GDScript = null

static func _map_context() -> Object:
    if _map_context_script == null:
        _map_context_script = load(MAP_CONTEXT_PATH) as GDScript
    return _map_context_script.instance if _map_context_script else null
```

`preload()` is **not** a substitute — it is resolved at parse time too. Neither is a bare type
annotation: `var v: ModelTurntableViewer` is as fatal as instantiating one. Loosening the
annotation to `Node`/`Object` is the other half of the pattern, and is what most of the fixes are.

The seams that exist today (each documented at its call site):

| Seam | Reached from |
|---|---|
| `VideoSettings` → `ShadowCasterApplier` | autoload; the `GeometryInstance3D` shadow walk |
| `OceanState` → `MapContext` | autoload |
| `FF27SaveManager` → `MapContext` / `WorldBuilder` / `WorldDroppedItem` | autoload |
| `ZoneData` → `MapContext` | autoload, via `FF27SaveManager` |
| `SkillTreeLibrary` → `MapContext` / `ProceduralMapRegistry` | autoload, via `SkillEffects` |
| `PlayerCharacter` → `UnitModelFactory` / `PlayerAvatar` | autoload |
| `AssetCatalog` → `GlbLibrary` | autoload, via `ModLoader` |
| `EILibrary` → `EIMapType` (extracted enum) | autoload, via `ModLoader` |
| `PauseOverlay` → `ObjectEditor` | TCG boot path |
| `DevCheats` → `HumanoidBodyShape` | TCG boot path |
| `AssetPickerGrid` → `ModelThumbnailer` / `UnitModelFactory` | TCG boot path, via the Card Editor |
| `CardEditorController` → `ModelTurntableViewer` / `UnitModelFactory` | TCG boot path |

**`python3 tools/reach3d.py .` is the cheap way to check a change before paying for an export.** It
walks the same graph GDScript resolves at parse time — roots are the `[autoload]` list plus
`tcg_main_controller.gd` plus the plugin entry, edges are `preload()` and any `class_name`
reference with comments and string literals stripped — and prints every reachable script that names
a 3D class, with the chain that pulled it in. It exits non-zero when anything is tainted, so it
drops straight into a pre-commit hook or CI. It reported **0 tainted of 263 reachable** when this
landed; a new seam will show up there long before it shows up as a black screen.

## Size: 1.1 GB → 108 MB

`exclude_filter` (identical on both standalone presets) drops:

```
ff27/assets/*, shared/data/outfits/*, shared/3d/bodies/*, empire_icon/assets/*,
mods/*, tools/*, docs/*, architectural_mapping/*, filesystem_agent/*, filesystem_agent_code/*
```

Patterns are matched against the path **without** the `res://` prefix.

### The `model_scene` trap

`ff27/assets/*` cannot simply be excluded. `CardDefinition` carries an optional 3D representation
for the layers that render cards as world objects (`model_scene`, consumed by
`shared/util/unit_model_factory.gd` for the Empire Icon RTS). **278 of the 489 shipped cards set
it**, each a hard `ExtResource` dependency on a rig under `ff27/assets/characters/` or
`ff27/assets/creatures/` — ~165 MB the card game never touches.

Excluding those directories without more does not shrink the build, it **breaks** it: every
affected card fails to load with `Can't load dependency`, taking the whole card database down.

`addons/tcg_only_strip/` fixes it. During a `tcg_only` export only, it hands Godot a copy of each
CardDefinition with `model_scene` cleared, so nothing references the models and they can be
excluded. Every other export sees `_begin_customize_resources()` return `false` and is not touched
at all — no copies, no traversal, no cost.

> **The exclude_filter and the strip plugin must move together.** Clear `model_scene` without
> excluding the models and the build just stays big; exclude the models without clearing
> `model_scene` and the build stops loading cards.

## Versioning

`Constants.BUILD_VERSION` is the single source of truth for the build number and is what the
Icons & Minions **About screen** shows in its "Build" row. Both products read the same constant.

The version is *also* spelled out by hand in three `export_presets.cfg` output filenames (the
FestQuest Linux preset and both Icons TCG presets). **Bump all four together** — nothing enforces
it, so a stale filename is the failure mode to watch for.

Three player-facing files carry the number too, and go with the same bump:

| File | What to change |
|---|---|
| `README.md` | the badge line, and both filenames in the Download table |
| `KNOWN_ISSUES.md` | the H1, and any repro command naming the binary |
| `CHANGELOG.md` | promote `## Unreleased` to `## <version> — <title>`, open a fresh `Unreleased` |

Historical documents — `docs/audit/*` and `docs/TCG_MICRO_BUILD_AUDIT.md` — are measurements taken
against a named build. **Do not bump those**; the version in them is part of the finding.

## Building

```bash
tools/build_no3d_templates.sh   # once per engine version — see "The custom engine template"
mkdir -p build/iconstcg   # Godot fails with "The given export path doesn't exist" otherwise
godot --headless --export-release "Icons TCG — Linux"    # → build/iconstcg/IconsTCG_<version>.x86_64
godot --headless --export-release "Icons TCG — Windows"  # → build/iconstcg/IconsTCG_<version>.exe
```

Godot does **not** create the export directory for you; it errors out instead.

The custom templates in `build/templates/` are a prerequisite — `build/` is git-ignored, so a fresh
clone has to build them before its first standalone export. Stock Godot templates for the matching
engine version must also be installed, because the **full** FestQuest presets use them.

`build/` is git-ignored. The `Icons TCG Standalone Strip` plugin must be enabled (it is, in
`project.godot`'s `[editor_plugins]`). The line to watch for in the export log is:

```
[TCGOnlyStrip] tcg_only export — clearing CardDefinition.model_scene
```

**If that line is missing, the export is broken**, not merely large: the models were excluded but
the cards still reference them, so the card database will fail to load.

The `Cleared model_scene on N CardDefinitions` line that follows is *not* a health check —
**N = 0 is normal on a repeat export**. Godot caches customized resources under
`.godot/exported/<configuration-hash>/`, so an unchanged re-export reuses last run's copies and
never calls `_customize_resource`. The output is still correct.

To verify a pack without installing export templates:

```bash
godot --headless --export-pack "Icons TCG — Linux" /tmp/iconstcg.pck
cd /tmp && godot --headless --main-pack /tmp/iconstcg.pck --quit-after 240
```

Expect **zero** `ERROR` lines. Note that running a pack under the *editor* binary sets
`OS.has_feature("editor")`, so `CardDatabase` takes its directory-scan branch and reports
`registered cards in DB = 0` — an artifact of the harness, not a fault. A real templated export
takes the manifest branch.

## Adding a mini-game later

1. Add it to `PluginLoader._FIRST_PARTY_PLUGINS` with its `game_id`.
2. Add its achievements to `AchievementMgr.ROSTER` tagged with `"game"`, and its id to `GAME_ORDER`.
3. Add its theme contexts to `UIThemeMgr.CONTEXTS` and its entry to `MiniGameSettings.GAMES`.

It is then automatically absent from the standalone and present in the full build. `BuildProfile`
is the only file that needs editing if a *second* standalone product is ever wanted.
