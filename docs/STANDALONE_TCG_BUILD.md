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
| `has_layer_stack()` | is there a CyberGIRL / overworld above this screen |
| `allow_save_to_core()` | the dev-tool editors' commit-to-`res://` button |
| `allow_builtin_modpacks()` | whether `res://mods/` loads |
| `is_game_available(game_id)` | per-mini-game scoping (both id spellings — `icons_tcg` and `icons_and_minions`) |

### Testing the standalone without exporting

Run with `--tcg-only` (`godot --tcg-only`, or Project Settings → Run). That flips every predicate.
The boot-scene override still needs a real export, since it is keyed on the feature tag itself.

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

## Building

```bash
mkdir -p build/iconstcg   # Godot fails with "The given export path doesn't exist" otherwise
godot --headless --export-release "Icons TCG — Linux"    # → build/iconstcg/IconsTCG_<version>.x86_64
godot --headless --export-release "Icons TCG — Windows"  # → build/iconstcg/IconsTCG_<version>.exe
```

Godot does **not** create the export directory for you; it errors out instead.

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
