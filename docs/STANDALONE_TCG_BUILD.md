# Standalone Icons TCG Build

One project, four shipping products.

| Product | Boots into | Contains | Export presets |
|---|---|---|---|
| **FestQuest 2027** | `ff27/scenes/main_menu.tscn` | Everything: FQ meta layer, VR RPG overworlds, the CyberGIRL, all five mini-games | "Windows Desktop", "Linux", "macOS" |
| **Icons TCG** | `icons_tcg/scenes/tcg_main.tscn` | The Icons & Minions card game alone | "Icons TCG — Linux", "Icons TCG — Windows", "Icons TCG — Android" |
| **Icons Mini** | `icons_mini/scenes/mini_main.tscn` | The unified mini-games build — see "The Icons Mini build" below | "Icons Mini 2D — Linux/Windows/Android", "Icons Mini 3D — Linux/Windows/Android" |
| **Icons TCG (web)** | `icons_tcg/scenes/tcg_main.tscn` | The same card game, in a browser tab — see `docs/systems/build/web.md` | "Icons TCG — Web" |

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
custom_features="tcg_only,season_s25,lowres_art"  # the web build — same product, smaller art
custom_features="season_s25,season_s26"           # full FestQuest — S25 + S26, S27 stripped
```

`lowres_art` is a third, orthogonal axis: not which layers and not which seasons, but at what
quality the art in this pack is encoded. Only the web preset declares it. See `docs/systems/build/web.md`.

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

**Guard the `load()`, not the use.** A seam that loads unconditionally and checks the result for
null is *correct* — the caller handles it — but it is not quiet. In a `disable_3d` build the script
can never parse, and Godot logs the entire parse failure before returning null. Measured on the
shipped standalone: 25 `Parse Error` lines per session from the `MapContext` / `WorldBuilder` chain
alone. On desktop nobody reads stdout; in the browser build that is 25 red errors in every player's
devtools, and it reads as a broken game. So the predicate goes **first**:

```gdscript
func _map_context() -> Object:
	if not BuildProfile.has_3d():
		return null              # never ask for a script this binary cannot parse
	if _map_context_script == null:
		_map_context_script = load(MAP_CONTEXT_PATH) as GDScript
```

Every seam in the table below now follows it, and a fresh boot of both the desktop standalone and
the web build logs zero errors.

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

### The `.tres.remap` trap

Nothing here is standalone-specific — it bites **every** exported build, and it is the single most
common way a screen that works perfectly in the editor ships broken.

A packed build does not contain `foo.tres`. It contains `foo.tres.remap`, a stub pointing at the
binary `.res` under `res://.godot/exported/`. `ResourceLoader.load("…/foo.tres")` follows the remap
and works unchanged — but a **directory scan does not**:

```gdscript
for file in dir.get_files():
    if file.ends_with(".tres"):   # matches everything in the editor, NOTHING in an export
```

There is no error and no warning. The list is simply empty, and whatever the screen builds out of
that list is empty with it. Godot's `--export-release` is silent about it, and
`tools/verify_scripts_parse.tscn` cannot see it either — the code parses fine.

**Use `ResourceLibrary.list_resource_paths()`** (`shared/util/resource_library.gd`). It matches both
forms and trims the `.remap` suffix so the path can go straight to `load()`. Loaders that need the
scan at *startup* (CardDatabase, the weapon registries) instead take the manifest route: an
`OS.has_feature("editor")` branch, with an export plugin injecting a JSON path list into the PCK.

> **0.5.0 shipped this bug.** `ProfileCreatorOverlay` — the first-run "name yourself and pick a
> starter deck" prompt — scanned `shared/data/decks/common/` with a bare `.ends_with(".tres")`.
> In the export every guild page came up with zero decks, so no deck was ever selected, so
> `Start Playing` could never light up. The prompt is modal and uncancellable on first run: a new
> player was trapped on a blank screen with no card art and no way forward. It also *looked* like
> "the build has no card art", because that screen is the only one a new profile can reach.
> Fixed by routing through `ResourceLibrary`, plus a guard that degrades to name-only rather than
> trapping the player if the scan ever comes up empty again.

## The Android build

"Icons TCG — Android" is the same micro build (`tcg_only,season_s25`, identical
`exclude_filter`) exported as an arm64 APK. Environment, preset details, the touch input model
(long-press = right-click, tap-to-inspect previews, the `TouchTooltip` autoload, the
`UITouch` size floors) and the open touch UX gaps all live in
`docs/ANDROID_TOUCH_AUDIT.md` — read that before changing anything touch-gated. Two build
notes that belong here:

- The Android preset uses the **stock** export templates: the custom 3D-less engine template
  is desktop-only, so the APK carries the full engine. The `.pck` content matches the other
  micro-build presets.
- Godot refuses any Android export without a valid `java_sdk_path` in Editor Settings, even
  with gradle builds off (apksigner needs it). The SDK lives at `~/Android/Sdk`, the debug
  keystore at `~/.local/share/godot/keystores/debug.keystore`.

## The Icons Mini build

The third product: every mini-game, no overworld, no CyberGIRL. It boots to its own title screen
(`icons_mini/scenes/mini_main.tscn` / `MiniMainController`) — the shared ProfileBar on top (with
the same first-run username + starter-deck prompt the TCG title uses), one **MINI GAMES** entry
that opens the game list (each row tagged 2D/3D on the right), and MODS / EXIT at the bottom.
Games launch via `GameLayerMgr.launch_standalone()`, so each layer's own Exit
(`pop_layer()` on an empty stack) returns to the Icons Mini title; exiting the title exits the
program.

Two custom feature tags, mirroring `tcg_only`:

| Tag | Meaning |
|---|---|
| `icons_mini` | the product. Boot-scene / window-title overrides in `project.godot` (`run/main_scene.icons_mini`), plus `BuildProfile.is_icons_mini()` |
| `mini_2d` | the 2D branch, declared ON TOP of `icons_mini`. `BuildProfile.is_mini_2d()` |

Two branches, six presets:

| Branch | custom_features | Games | Engine template (desktop) | Output |
|---|---|---|---|---|
| **2D** | `icons_mini,mini_2d,season_s25` | Icons TCG + Icons TD | the `disable_3d` custom templates (`build/templates/`) | `build/iconsmini/IconsMini2D.*` |
| **3D** | `icons_mini,season_s25` | all five mini-games | stock | `build/iconsmini/IconsMini3D.*` |

What follows from the branch split:

- `BuildProfile.is_game_available()` scopes the plugin roster, achievements, theme contexts and
  settings tabs per branch (it now folds every id spelling — `tcg`/`icons_tcg`/`icons_and_minions`,
  etc. — to one canonical id). `has_3d()` is true only on the 3D branch.
- The **2D branch** uses the Icons TCG micro build's exact `exclude_filter` (no `ff27/assets`, no
  3D bodies/outfits, no Empire Icon assets) and therefore needs the same `model_scene` strip:
  `addons/tcg_only_strip` now also fires when an export carries `icons_mini` + `mini_2d`
  (watch for `[TCGOnlyStrip] icons_mini 2D export — clearing CardDefinition.model_scene`).
  `tools/reach3d.py` walks the 2D boot path too (mini_main + the Icons TD entry are roots).
- The **3D branch** keeps every model the mini-games reach and strips the rest — see
  "Pruning the 3D branch" below. It went from ~1.1 GB to a **296 MB** pack that way.
- Both branches ship **S25 only** (`season_s25`), matching the micro build: same season excludes,
  same 196-card manifest count to watch for in the export log.

### Pruning the 3D branch

The 3D branch started at a ~1.1 GB pack, effectively all of it `ff27/assets` (1141 MB imported) plus
the avatar pipeline (`shared/data/outfits` 227 MB, `shared/3d/bodies` 68 MB). It now ships **637 MB**.

**Read this before trying to cut it further, because the obvious prune is wrong.** Every 3D asset
pack here (Quaternius terrain + characters, the UE "Universal Base Characters", MakeHuman bodies and
outfits) ships its textures as loose `.png`/`.jpg` beside each model. Open a model's imported `.scn`,
grep it for `res://` or `uid://`, and you will find nothing — which looks exactly like "the importer
embedded the textures, so the loose ones are dead weight". A first pass at this shipped that
conclusion and the build died on its first boot:

```
ERROR: No loader found for resource: res://…/T_Hair_2_BaseColor.png (expected type: Texture2D)
ERROR: Can't load dependency: 'res://…/T_Hair_2_BaseColor.png'.
ERROR: Failed loading resource: res://.godot/imported/Superhero_Female_FullBody.gltf-….scn
```

A `.scn` is a **compressed** binary file. Grepping its bytes proves nothing about its dependencies.
Ask Godot instead — `ResourceLoader.get_dependencies()`, wrapped up as **`tools/model_deps.gd`**:

```bash
godot --headless --script tools/model_deps.gd
```

Its verdict on this project: **1047 MB of those textures are genuinely referenced and only ~125 MB
are dead** — and 95 MB of that dead weight sits inside ModularOutfitsFantasy, which goes anyway.
There is no big safe texture prune. Run this tool before adding anything to
`BuildProfile.MINI_3D_STRIPPED_GLOBS`.

So the list stays small, and holds only what nothing references at all:

| Stripped | Why it is safe |
|---|---|
| `ff27/assets/gear/ModularOutfitsFantasy/*` (~531 MB) | the FF27 clothing pack. No `.tres` / `.tscn` anywhere references it — `OutfitRegistry` finds it by a runtime directory scan, which just comes back empty. Models and textures leave together |
| `ff27/assets/{dungeon,props,building}/*` (~3 MB) | overworld-only prop sets |

Everything else is kept because something reaches it: the UE rigs 100 cards name via `model_scene`,
`Fox.glb`, the shared animation GLBs, the 12 trees `EILibrary` names per biome, the
`gear/components` meshes 211 weapon `.tres` hold hard `ExtResource` deps on, and the avatar pipeline
behind `mg_arch_mage_mara` (the one card that sets `model_character_id`, with no `model_scene` to
fall back to).

`addons/asset_manifest` prunes its injected catalogue by the same list, so the dev-tool asset
browsers never advertise a file the pack lacks. Watch for `(Icons Mini 3D pruning applied)`.

**The remaining lever needs a mechanism a filter cannot express.** Most models under `terrain/` and
`characters/` are not reachable from any mini-game (Empire Icon names 12 of 89 trees; the cards use a
handful of the 57 character rigs), and their textures are the bulk of what is left. Godot's
`exclude_filter` cannot state a whitelist — include is applied first and exclude always wins — so
cutting them means an export plugin that walks the reachable set and calls `skip()` on the rest, the
same shape as `addons/tcg_only_strip`. A reachability closure measured at **~688 MB**, so the
realistic prize is a few hundred MB, not another order of magnitude.

### Verifying a pack by content

An `exclude_filter` mistake is silent: Godot's `--export-release` says nothing when a filter strips a
file something depends on, and nothing when a filter fails to match and ships weight you meant to
drop. `tools/verify_scripts_parse.tscn` cannot see it either — the code parses fine.
**`tools/pck_contents.py`** reads the pack's own file table:

```bash
godot --headless --export-pack "Icons Mini 3D — Linux" /tmp/mini3d.pck
tools/pck_contents.py /tmp/mini3d.pck --sources      # weight attributed back to source asset trees
tools/pck_contents.py /tmp/mini3d.pck \
  --require 'ff27/assets/characters/*.import' 'ff27/assets/terrain/*.import' \
  --forbid  'ff27/assets/gear/ModularOutfitsFantasy/*'
```

`--require` / `--forbid` exit non-zero, so they drop into a build script. Pack paths are stored
**without** the `res://` prefix, and an imported asset ships as a small `<source>.import` stub beside
its artifact under `.godot/imported/` — so require its `.import`, not the bare source.

`--sources` exists because a raw listing attributes nearly everything to one opaque
`.godot/imported` bucket; it reads the project's `.import` files to map each artifact back to the
asset tree that produced it, which is the ledger a filter is actually judged by.

**Content checks do not replace booting the pack.** The broken build above passed every static check
and failed on the first frame, because loading a card loads its `model_scene`. Always finish with:

```bash
godot --headless --main-pack /tmp/mini3d.pck --quit-after 200   # expect zero ERROR lines
```

Testing from the editor: `--icons-mini` (3D branch behaviour) or `--mini-2d` (implies
`--icons-mini`) — the Icons Mini equivalents of `--tcg-only`. `MainMenu._ready()` redirects to
`mini_main.tscn` for those runs, same as the TCG redirect.

Android: both Icons Mini APK presets use the stock templates and the same environment as the
Icons TCG APK (`docs/ANDROID_TOUCH_AUDIT.md`). There is no release keystore on the dev machine,
so APKs are exported **debug-signed** (`--export-debug`), matching how the Icons TCG APK is
produced today; a release keystore in the preset (or the `GODOT_ANDROID_KEYSTORE_RELEASE_*`
environment variables) upgrades that without other changes.

## Versioning

`Constants.BUILD_VERSION` is the single source of truth for the build number and is what the
Icons & Minions **About screen** shows in its "Build" row. Both products read the same constant.

The version is *also* spelled out by hand in `export_presets.cfg`, in **ten output filenames** —
the FestQuest Linux preset, all three Icons TCG presets, and all six Icons Mini presets — plus the
three Android `version/name` fields. **Bump every one of them with `BUILD_VERSION`** — nothing
enforces it, so a stale filename is the failure mode to watch for.

Icons TCG spells it `IconsTCG_<version>.<ext>` (underscore); Icons Mini spells it
`IconsMini{2D,3D}-<version>.<ext>` (hyphen). Both are versioned as of 0.5.3-Alpha — the Icons Mini
outputs were unversioned before that, which made two builds of different vintage indistinguishable
in `build/iconsmini/`.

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

tools/build_web_template.sh     # once per engine version — the WEB engine template
tools/build_web.sh              # export + package for Cloudflare Pages (adds --deploy to publish)
```

The web build has its own script because it is more than an export: it also assembles the deploy
directory and checks the host's hard per-file size limit. See `docs/systems/build/web.md`.

**The Android presets take `--export-debug`, not `--export-release`.** No release keystore exists
for this project — only the debug one at `~/.local/share/godot/keystores/debug.keystore` — so a
release export gets as far as "Signing release APK..." and then fails with *"Could not find release
keystore, unable to export"*, having already written an unsigned, uninstallable `.apk` to the output
path. The shipped alphas are all debug-signed (`CN=Android Debug`); `docs/ANDROID_TOUCH_AUDIT.md`
has the environment details.

```bash
godot --headless --export-debug "Icons TCG — Android"       # → build/iconstcg/IconsTCG_<version>.apk
godot --headless --export-debug "Icons Mini 2D — Android"
godot --headless --export-debug "Icons Mini 3D — Android"
```

`build/` also carries a `.gdignore`, which the build scripts recreate because `build/` is
git-ignored. Without it Godot imports the web export's own PNG launcher icons back into the project
and ships them inside every other product's pack — 451 KiB of duplicate icons, measured. See
`docs/TCG_MICRO_BUILD_AUDIT.md` → Finding 9.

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
