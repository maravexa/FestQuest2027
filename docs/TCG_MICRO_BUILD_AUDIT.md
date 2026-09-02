# Icons TCG Micro Build — Size & Season-Gating Audit

Second-pass audit of the `tcg_only` standalone, measured against **0.4.2-Alpha** on Godot
4.7.1. It answers two questions:

1. **How big is the mini-game core actually?** — the number every other mini-game inherits.
2. **What has to be built to toggle exported content by season?** — S25-only now, S25+S26 next,
   S27 never, with the micro build maintained alongside the full game forever.

Companion to `docs/systems/build/icons-tcg.md`, which documents the mechanism that exists today.
This one documents what it costs and what is missing.

## Method

Everything below is measured, not estimated:

```bash
godot --headless --export-pack "Icons TCG — Linux" /tmp/iconstcg.pck
```

The `.pck` directory (format 4 — the index moved to the tail of the file in 4.7) was parsed
directly and every `.godot/imported/*.ctex` / `*.oggvorbisstr` entry was attributed back to its
source `.png` / `.ogg` through the project's `*.import` files. A second throwaway preset was
exported with S26/S27 content excluded to verify the saving and surface the breakage.

## The ledger

| | bytes |
|---|---|
| Shipped binary (`IconsTCG_0.4.2-Alpha.x86_64`) | **110.9 MiB** |
| ├ Godot export template (`linux_release.x86_64`) | 70.06 MiB — **63%** |
| └ Embedded `.pck` | 40.9 MiB — 37% |

The pack itself, 40.44 MiB of payload across 4,880 entries:

| Bucket | MiB | % of pack | Files |
|---|---:|---:|---:|
| `assets/card_art/s25` | 15.09 | 37.3% | 201 |
| `assets/concept_art/s25` | 11.22 | 27.7% | 94 |
| `assets/card_art/s26` | 4.10 | 10.1% | 145 |
| `assets/audio` | 2.66 | 6.6% | 23 |
| `.godot/exported` (model-stripped CardDefinition copies) | 2.03 | 5.0% | 1,225 |
| **GDScript — sibling layers** (ff27, empire_icon, icons_td, icon_brawl, icon_arena, cyber_girl) | 2.07 | 5.1% | ~700 |
| **GDScript — Icons TCG itself** (`icons_tcg/scripts` + `icons_tcg/ui`) | 1.03 | 2.5% | 259 |
| **GDScript — shared spine** (shared, autoloads, plugin_api, core) | 0.81 | 2.0% | ~330 |
| `assets/card_art/s27` | 0.57 | 1.4% | 8 |
| `.tres` data, manifests, Godot metadata | 0.86 | 2.1% | ~1,900 |

### So: how big is the core?

**≈ 2.3 MiB of code and data.** The card game's own logic and UI compile to **1.03 MiB** of
bytecode; the shared spine it actually calls adds ~0.8 MiB; its `.tres` data and manifests add
~0.5 MiB. Every mini-game that keys off this core inherits roughly that, and it is *noise* next
to what surrounds it.

**92% of the pack is art and audio. 63% of the shipped binary is the engine.** Any size work that
targets code is targeting the wrong 2%. This is the single most important finding in the audit —
it should redirect effort away from "strip the code" and toward art scope, gallery scope, and the
export template.

Two numbers worth holding onto:

- The **entire project** — all five mini-games, the FQ meta layer, the overworld, the character
  system — is **3.9 MiB of GDScript bytecode**.
- Season 25 card art alone is **four times** the size of every line of code in the repository.

## Finding 1 — There is no build-time season gate at all — **RESOLVED**

> Built and shipping. `season_s25` / `season_s26` / `season_s27` custom feature tags drive
> `BuildProfile.shipped_seasons()`, with **no tag meaning every season** so the full FestQuest
> presets are untouched. Both Icons TCG presets now declare `tcg_only,season_s25`.
>
> Verified in a real export: the manifest injects **196 card paths, not 489**, the binary loads 196
> S25 cards and zero S26/S27, and the export is error-free. `tools/season_probe.gd` reports the same
> from an editor run via `--seasons=s25`. Full mechanism in `docs/systems/build/icons-tcg.md` →
> "Which seasons a build ships".
>
> The section below is the original analysis, kept because the reasoning still explains *why* the
> gate is shaped the way it is.


`tcg_only` gates *layers*. Nothing gates *seasons*. The standalone today ships all 489 cards, all
354 card-art images across S25/S26/S27, and both concept-art seasons — S27 included, which has no
release path in any build.

Season filtering today is entirely a **runtime, per-profile** concern:
`StatsMgr.is_season_unlocked()` → `filter_unlocked_seasons()` is the READ boundary, and
`Constants.S26_RELEASED` is a content-readiness flag layered on top. Neither removes a byte from
the export, and `/opensesame` can open a season regardless.

### The trial export

A throwaway preset excluding `shared/data/cards/s26|s27`, `assets/card_art/s26|s27`,
`assets/concept_art/s26`, and the S26 deck folders:

| | pack payload | pack file |
|---|---:|---:|
| Current standalone | 40.44 MiB | 40.96 MiB |
| S25-only trial | **35.00 MiB** | 35.40 MiB |
| Saving | −5.44 MiB | **−13.5%** |

It exported clean, and it would boot — but **only by accident**:

- `addons/card_manifest` still injected **all 489 card paths**. In the packed build
  `CardDatabase._load_from_manifest()` would `ResourceLoader.load()` 293 missing paths, emit 293
  `push_warning` lines, and register 196 cards. Non-fatal, but wrong, noisy, and one refactor away
  from becoming fatal.
- The concept-art manifest still injected 95 paths, so `ConceptArtLibrary` would build an empty
  S26 tab.

**The manifest export plugins are the load-bearing gap.** They are the only two places that
enumerate season content at export time, and neither knows what season is.

### What a season gate has to touch

The good news is that the content is cleanly separable. Verified:

- **Decks reference cards by `StringName`, never `ExtResource`** — dropping S26 card `.tres` cannot
  break an S25 deck.
- **No S25 resource hard-references any S26/S27 file.** Checked across all S25 cards, starter decks,
  rarity/tournament deck pools, brackets and icon decks.
- **Brackets are already S25-only** (`season_filter = Array[int]([0])`).
- **Achievements are already effectively S25-scoped** — 44 entries, and the only faction-specific
  ones name S25 guilds.

The gate itself is small. Proposed shape, mirroring the existing one-tag idiom:

```gdscript
# shared/util/build_profile.gd
## Seasons this binary physically ships content for. Declared by per-season custom feature
## tags on the export preset (`season_s25`, `season_s26`, …). NO season tag = every season,
## so the full FestQuest presets need no edit.
static func shipped_seasons() -> Array[int]
static func ships_season(season: int) -> bool
```

Tested from the editor with `--seasons=s25,s26`, mirroring the existing `--tcg-only` flag.

Consumers, in dependency order:

| # | Site | Change |
|---|---|---|
| 1 | `StatsMgr.is_season_unlocked()` | `and BuildProfile.ships_season(season)` |
| 2 | `addons/card_manifest` (both manifests) | skip `sXX/` folders absent from `features` |
| 3 | `ConceptArtLibrary.SEASON_FOLDERS` | filter through `ships_season` |
| 4 | `CardDatabase._default_texture_path` / `_theme_texture_path` | trim the `["s25","s26","s27"]` probe list |
| 5 | `deck_builder_controller.DECK_DIRS` | filter the S26 rows |
| 6 | `guild_select_controller` starter-deck paths (l. 834, 843) | filter |
| 7 | `campaign_main_controller.SEASONS[].available` | `ships_season(...) and S26_RELEASED` |
| 8 | Export presets | add the season excludes + `custom_features="tcg_only,season_s25"` |
| 9 | `addons/tcg_only_strip` | bump `CUSTOMIZATION_VERSION` if the customisation changes |

**Change #1 is the one that carries the design.** `filter_unlocked_seasons()` is already the
single READ boundary, so gating `is_season_unlocked()` makes the guild-select rows, the card
browser's per-season filter sections, the quickplay season rows, and the shop fall into line for
free — and makes `/opensesame` structurally unable to open a season whose content is not in the
binary. Sites 5–7 only need touching because they bypass that boundary with hardcoded paths;
routing them through it would be the cleaner fix.

`Constants.S26_RELEASED` should survive as-is. It answers "is the art finished?", which is a
different question from "is the content in this binary" — the S25+S26 build wants both true, and
the micro build wants the second false regardless of the first.

## Finding 2 — Concept art is 28% of the standalone — **WON'T FIX**

> Decided: the gallery stays in every build. The numbers below are kept as the record of what that
> choice costs, not as a pending action.


`assets/concept_art/s25` is **11.22 MiB across 94 images** — the second-largest item in the pack,
larger than every S26 and S27 asset combined, and three times the size of all the code.

It is a Player Profile → Gallery extra: no `CardDefinition`, no stats, no economy. Compression is
already correct (`compress/mode=1`, `lossy_quality=0.9`, sources downscaled to 768 px wide;
`tools/set_art_compression.py --check` reports zero drift across all 453 imports), so there is no
tuning left — only a scope decision.

Dropping it would have taken the S25 pack from 35.0 → 23.8 MiB, a further 32% — the largest single
content lever there was. It stays: the art surviving and being seen is the point of shipping it,
and after Finding 3 the engine gave back 29 MiB without costing any content at all.

## Finding 3 — The engine template is 63% of the binary — **RESOLVED**

At 70.06 MiB, the stock `linux_release.x86_64` template outweighed everything the project put in
the pack by nearly 2:1.

**This is now fixed.** Both standalone presets build against custom templates compiled with
`disable_3d=yes`:

| | Stock | `disable_3d` | Saved |
|---|---:|---:|---:|
| Linux template | 70.1 MiB | 41.1 MiB | 29.0 MiB |
| Windows template | 104.2 MiB | 43.9 MiB | 60.3 MiB |
| **Shipped Linux binary** | **110.9 MiB** | **82.0 MiB** | **28.9 MiB (−26%)** |
| **Shipped Windows binary** | ~145 MiB | **84.7 MiB** | ~60 MiB (−42%) |

Verified: the binary boots `tcg_main.tscn`, loads all 489 cards across 852 resources, and produces
**zero** ERROR lines. A stock-template control build of the same commit produces a byte-identical
log apart from the engine version banner.

The audit predicted this would require excluding sibling-layer code first (Finding 4). That turned
out to be wrong, and in a useful way. The real blocker was never *how much* 3D code shipped — it
was **where the parse graph reached**. GDScript resolves class names at parse time, so a single
`var player: CharacterBody3D` inside an autoload was fatal while an entire unreferenced 3D
subsystem sitting in the pack was harmless.

Measured with `tools/reach3d.py`, the load path reached **59 3D-naming scripts from 6 roots** —
which collapsed to **0** after twelve small seams were rewritten to `load()` their 3D half by path
at run time (see `docs/systems/build/icons-tcg.md` → "The rule this imposes on the code"). No layer
was excluded and no feature was dropped; only the Card Editor's 3D turntable tab is absent from the
standalone, where it had nothing to render anyway.

## Finding 4 — Sibling-layer code still ships, and the autoloads are why

2.07 MiB of `ff27/`, `empire_icon/`, `icons_td/`, `icon_brawl/`, `icon_arena/` and `cyber_girl/`
bytecode is in the micro build. `icons_tcg/` calls **21 of the project's 47 autoloads**; ten of the
26 it never touches are other layers' scripts registered in `[autoload]`:

`OceanState`, `InventoryManager`, `BlacksmithManager`, `RangedStateStore`, `ShipyardManager`,
`FF27SaveManager`, `IconsTDSaveManager`, `EmpireIconSaveManager`, `IconArenaSaveManager`,
`IconBrawlSaveManager`.

`STANDALONE_TCG_BUILD.md` is right that Godot will not honour feature overrides in `[autoload]`.
But that only rules out *declaring* them conditionally, not *instantiating* them conditionally:
replace the ten per-layer entries with one `LayerBootstrap` autoload that `add_child()`s the real
managers by `BuildProfile`. That is the prerequisite for excluding those directories at all, and
hence for Finding 3.

Note this is a **liftability** win as much as a size win. `icons_tcg/` already references only
`shared/data`, `autoloads/constants`, `assets/` and one `shared/ui` path outside itself — the card
game is genuinely portable today. The coupling is entirely in the autoload list.

## Finding 5 — Dead content in every build

| Item | Size | Note |
|---|---:|---|
| ~~`test_cyber_girl.tscn`~~ | — | **DELETED.** It was orphaned (its script `test_cyber_girl.gd` was never in git) and produced 3 `ERROR` lines in every export, full build included. Exports are now error-free. |
| `shared/data/asset_manifest.json` | 100 KB | Injected by `addons/asset_manifest`; enumerates GLB models and images that the micro build's `exclude_filter` already removed. A manifest of absent files. |
| `shared/data/weapons` | 41 KB / 232 `.tres` | Overworld gear. |
| `shared/data/CREDITS_makehuman.json` | 34 KB | Character-system credits. |
| `shared/data/cosmetics`, `ships`, `clothing_palettes`, `characters` | ~small | Character/overworld data with no TCG consumer. |

Individually trivial; collectively ~200 KB and, more usefully, a signal that the `exclude_filter`
is a denylist of known-big directories rather than an allowlist of what the product needs.
An allowlist (`export_filter="all_resources"` → explicit `include_filter`) would make new content
default to *excluded* from the micro build instead of default-included.

## Finding 6 — Release blocker: no Windows export template — **RESOLVED**

`~/.local/share/godot/export_templates/4.7.1.stable/` held only the two Linux templates, so the
`Icons TCG — Windows` preset could not be exported at all. The full official 4.7.1 set (35 files,
Windows + macOS + Linux) is now installed, and custom `disable_3d` Windows templates are built
alongside it. `Icons TCG — Windows` exports successfully.

**One pre-existing issue surfaced by that first Windows export:** `project.godot` sets
`config/icon="res://icon.svg"`, and that file has never existed in the repository. Every Windows
export therefore fails icon embedding with `Invalid icon file` and ships with the default Godot
icon. Harmless but visible on the shipped `.exe`; it needs an actual icon asset, not a code change.

## Sizes

Measured, not projected, except where marked:

All measured, on the same commit:

| Build | Linux binary | Windows binary |
|---|---:|---:|
| Baseline — all seasons, stock template | 110.9 MiB | ~145 MiB |
| + `disable_3d` engine template | 82.0 MiB | 84.7 MiB |
| **+ S25-only season gate — what ships today** | **76.5 MiB** | **79.1 MiB** |
| | **−31%** | **−45%** |

The S25 pack is 35.0 MiB of the 76.5.

The concept-art gallery stays — that was a product decision, so the 11.2 MiB in Finding 2 is not on
the table. What is left is small: sibling-layer code (~2 MiB, Finding 4) and dead data (~200 KB,
Finding 5). The S25+S26 release costs one extra feature tag and one shorter `exclude_filter`, and
lands around 82 MiB.

### A known, pre-existing wart

Both builds intermittently log `2 resources still in use at exit` on quit —
`assets/audio/music/menu_theme.ogg` held by `AudioMgr`'s music player past shutdown. It is a
shutdown-order race (it does not reproduce on every run), it is cosmetic, and it is **not** from
either change here: it reproduces identically on a stock-template control build of the same commit,
`autoloads/07_audio_mgr.gd` is unmodified from HEAD, and no diff in this work touches audio. It is
absent from the Aug-11 `0.4.1` binary, which predates the Jukebox/audio work — so it arrived with
that, and is worth a look on its own terms.

## Recommended order of work

**Everything blocking the S25 release is done.** The season gate is built and verified (Finding 1);
`test_cyber_girl.tscn` deleted (Finding 5); official Windows templates installed and the
`disable_3d` custom templates built, wired in and verified (Findings 3 and 6); the gallery question
answered — it stays (Finding 2).

**Shipping S25+S26** is two edits to each Icons TCG preset: add `season_s26` to `custom_features`
and drop the six `s26` entries from `exclude_filter`. Flip `Constants.S26_RELEASED` when the art is
finished. Nothing else.

**Leftovers, whenever.** `LayerBootstrap` and an allowlist `include_filter` (Findings 4 and 5) are
together worth about 2 MiB now that the engine question is settled — real, but no longer urgent.
Two things are worth more than either: a Windows icon asset (Finding 6), and the `menu_theme.ogg`
shutdown leak noted under Sizes.

**S27 is stripped from every shipping preset.** All three FestQuest presets now declare
`custom_features="season_s25,season_s26"` and exclude `shared/data/cards/s27/*` +
`assets/card_art/s27/*` — the only two places S27 content lives. Verified: the full-build manifest
injects **447 card paths** (196 S25 + 251 S26) and the pack contains **zero** S27 entries.

Nothing is lost for authoring. Custom features exist only in exported binaries, so S27 remains fully
present in the editor and in `--script` tools; only shipped builds drop it. Re-adding it is one tag
plus one shorter `exclude_filter` per preset.

## Addendum — second pruning pass, 0.5.3-Alpha (web build)

Re-measured on 0.5.3-Alpha while adding the browser build (`docs/systems/build/web.md`). The original
audit's central finding held up exactly: **the code is still noise and the art is still the build.**
Two new levers were found, one of which applies to every product.

### Finding 7 — the project icon shipped 3.5 MiB of raw SVG into every pack — **RESOLVED**

Finding 6 above noted that `config/icon` pointed at a file that did not exist. It was later fixed by
pointing it at `res://assets/icon.svg` — and that file is a **3.6 MiB** SVG which is really a
1920×1920 PNG in a base64 wrapper.

Godot force-exports the configured icon **as a raw file**, so it landed in the pack of all five
products, on top of its own 130 KiB imported `.ctex`. At 3.5 MiB it was the third-largest item in
the micro build, behind only the two art trees — for an app icon.

Replaced with `assets/icon.png`, 512×512, 101 KiB; the SVG master moved to
`shared/migrate/assets/icon_master.svg`, which every preset already excludes. Measured on the
Icons TCG S25 pack: **39.21 → 36.23 MiB payload**, and the same ~3 MiB comes off Windows, Android
and both Icons Mini branches.

### Finding 8 — art quality can be set PER PRESET — **RESOLVED, and it is the whole web build**

The original audit treated the art trees as a fixed cost, because Godot has no per-preset import
settings and the `<id>.png` path convention rules out a second art tree. Both are true, and neither
is the binding constraint: **`EditorExportPlugin._customize_resource()` is called for imported
textures**, handing the plugin the `CompressedTexture2D` keyed by its SOURCE `.png` path, and Godot
then rewrites that path's `.import` inside the pack to point at the replacement.

Verified on 4.7.1 with a throwaway probe plugin: 5,579 customize calls on a micro-build export, 340
of them textures. `addons/lowres_art/` is the production version — 768 px q0.90 → 512 px q0.80 for
card and concept art, active only on exports carrying the `lowres_art` feature:

| | | |
|---|---:|---:|
| 294 images re-encoded | 26.01 MiB | **9.35 MiB** |
| Icons TCG pack, S25 | 36.23 MiB | **19.15 MiB** |

Nothing on disk changes and the path convention is untouched, so this is available to any future
preset that wants a different quality point — not just the web one.

### Finding 9 — `res://build/` was being imported into every pack — **RESOLVED**

Found by diffing packs before and after this work. `build/` had only ever held exported binaries,
which Godot has no importer for. The web export writes **PNGs** there (the PWA launcher icons), and
Godot promptly imported them and shipped 451 KiB of duplicate icon `.ctex` inside every product's
pack. Fixed with a `build/.gdignore`; since `build/` is git-ignored, `tools/build_web.sh` and
`tools/build_web_template.sh` recreate the file so a fresh clone cannot regress.

The general lesson is the one Finding 5 already gestured at: `export_filter="all_resources"` means
**anything droppable into the tree ships by default**, including a build directory's own output.

### Finding 10 — an export plugin CANNOT prune GDScript — **WON'T FIX (needs a refactor)**

Finding 4 sized the sibling-layer bytecode at ~2 MiB and proposed a `LayerBootstrap` autoload.
`BuildProfile.MINI_3D_STRIPPED_GLOBS`' notes propose the general form: "an export plugin that walks
the reachable set and calls `skip()` on the rest". Both were tried against the four mini-game layers
the Icons TCG product cannot launch. Both fail, and the reasons are worth recording because they
close off the obvious approaches for good.

**`exclude_filter` breaks the boot.** Each layer registers a save-manager AUTOLOAD
(`EmpireIconSaveManager`, `IconsTDSaveManager`, `IconArenaSaveManager`, `IconBrawlSaveManager`), and
Godot instantiates every autoload regardless of feature tags. A directory-level exclusion produced
four `Failed to instantiate an autoload, can't load from path` errors at boot — measured in a real
web export, not predicted.

**`_export_file()` is never called for `.gd`.** This is the new finding. `skip()` lives on that hook
and there is no other per-file hook, but Godot compiles GDScript to `.gdc` in a **separate pass that
bypasses export plugins entirely**. Instrumented on 4.7.1: across a full micro-build export the hook
saw scenes, `.tres` resources and imported assets, and not one script — the plugin could skip 11
`.tscn`/`.tres` files (0.01 MiB) and nothing else. So the `skip()`-the-unreachable-set idea works for
models and scenes and **cannot** touch bytecode.

**What the prize actually is, and what would unlock it.** 0.66 MiB of pack across `empire_icon`,
`icons_td`, `icon_arena` and `icon_brawl` — smaller than Finding 4's ~2 MiB, because that figure
included `ff27/`, most of which is genuinely reachable. `tools/pack_reach.py` (new, written for this)
does the hard part of both remaining routes: it walks every reference kind — `preload`, `class_name`,
`ExtResource`, and run-time `load()` path strings — separating **hard** edges (the engine resolves
them for you) from **soft** ones (a `load()` some `BuildProfile` predicate can gate). It reports that
the four save managers have **zero** hard dependencies on their own layers: 4 files, 15.7 KiB out of
1,246 KiB.

So the unlock is one of two small refactors, not a plugin:

1. **Move those four scripts** out of their layer directories and repoint the four `[autoload]`
   lines. `empire_icon/*` and friends then become a one-line `exclude_filter` entry.
2. `LayerBootstrap` (Finding 4), which is the same idea generalised to every per-layer autoload.

```bash
tools/pack_reach.py . --product tcg              # what each product can and cannot drop
tools/pack_reach.py . --product tcg --why <path> # the shortest chain that drags a file in
```

### What is still on the table

Re-measured, ranked by what each takes off a **web download** (the desktop products pay the disk
cost but not the wait):

| Lever | Worth | Where it stands |
|---|---:|---|
| `lowres_art` at 448 px q0.75 instead of 512 q0.80 | −2.74 MiB | Available now; a quality decision, not a technical one |
| Re-encode the two music tracks (96 kbps) | −0.72 MiB | Changes every product, not just web — the import is shared |
| Sibling-layer bytecode | −0.66 MiB | Finding 10: needs one of two small refactors |
| Dead data (Finding 5) | ~200 KiB | Unchanged |
| Concept-art gallery | −3.7 MiB | Finding 2: product decision, settled — it ships |

Finding 4's ~2 MiB figure should be read as 0.66 MiB for the four sibling layers plus `ff27/`, whose
1.22 MiB is mostly genuinely reachable from autoloads rather than dead.

## Reproducing the measurements

```bash
mkdir -p build/iconstcg
godot --headless --export-pack "Icons TCG — Linux" /tmp/iconstcg.pck
```

Then parse `/tmp/iconstcg.pck`: format 4 stores `file_base` and the **directory offset** as two
`u64` at byte `0x18`; the file index lives at that directory offset, not at `0x70` as in formats
2–3. Attribute `.godot/imported/*` entries by scanning the project's `*.import` files for their
`dest_files` and mapping back to the source path.
