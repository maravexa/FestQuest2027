# Icons TCG — Web Build

The fourth shipping product, and the first one that has to travel over a network before it can
start: the Icons & Minions card game running in a browser tab, hosted on Cloudflare Pages.

| | |
|---|---|
| Export preset | `Icons TCG — Web` (`export_presets.cfg`, preset 12) |
| Feature tags | `tcg_only,season_s25,lowres_art` |
| Boots into | `icons_tcg/scenes/tcg_main.tscn` (via `run/main_scene.tcg_only`) |
| Engine template | `build/templates/web_release_no3d.zip` — custom, built by `tools/build_web_template.sh` |
| Build + package | `tools/build_web.sh [--deploy]` |
| Output | `build/iconstcg_web/` (raw export) → `build/iconstcg_web_dist/` (what gets deployed) |

It is the same product as the desktop micro build — same layers, same season gate, same content.
Read `docs/systems/build/icons-tcg.md` first; this file only covers what the browser changes.

## The constraint everything else follows from

**Cloudflare Pages refuses any single asset larger than 25 MiB, on every plan including Free**, and
allows 20,000 files per deployment on Free. A Godot web export produces exactly two files anywhere
near that size — `index.wasm` and `index.pck` — and *both* of them were over it:

| | stock | shipped | |
|---|---:|---:|---|
| `index.wasm` | 37.02 MiB | **21.15 MiB** | the engine |
| `index.pck` | 39.66 MiB | **16.54 MiB** | the game |

The whole deployment is 17 files and 38.3 MiB, largest 21.15 MiB.

### The number that decides where tuning effort goes

Disk size is what the host limit measures, but it is not what the player waits for. Cloudflare
compresses responses in flight, and the two big files respond to that completely differently:

| | on disk | over the wire | ratio | share of the download |
|---|---:|---:|---:|---:|
| `index.wasm` | 21.15 MiB | **5.47 MiB** | 3.9x | 29% |
| `index.pck` | 16.54 MiB | **13.60 MiB** | 1.2x | 70% |
| everything else | 0.55 MiB | 0.15 MiB | | <1% |

The wasm is machine code and compresses beautifully. The pack is already-compressed WebP inside
`.ctex` containers, so it compresses by almost nothing — and `.pck` is served as
`application/octet-stream`, which Cloudflare does not compress at all, so in practice the pack ships
at its full 16.54 MiB.

**So the pack is ~70% of what a player downloads while being under half the disk footprint.**
Engine tuning is what keeps the build legal (the 25 MiB limit is per file, and the wasm is the file
that gets near it); art tuning is what makes it fast — and it is why the art quality point was
dropped a step, below.

So this is not a "make it smaller if convenient" exercise. Either both files fit or the build cannot
be deployed to the intended host at all. `tools/build_web.sh` enforces both limits locally and fails
the build rather than letting the upload fail.

## Three levers, in the order they matter

### 1. The engine template — `tools/build_web_template.sh`

The web build does **not** ship on a stock Godot template, for the same reason the desktop
standalones don't: the engine was the biggest thing in the box.

| Lever | `godot.wasm` | brotli | |
|---|---:|---:|---|
| stock `web_release.zip` | 37.02 MiB | | over the limit by 10.8 MiB |
| `disable_3d` + `optimize=size` + the 3D module opt-outs | 29.76 MiB | | still over, by 3.6 MiB |
| `optimize=size_extra` (`-Oz`) + verified-unused module opt-outs | 22.78 MiB | 5.78 | fits, 2.2 MiB spare |
| **+ `disable_physics_2d` / `disable_navigation_2d` / `disable_xr`** | **21.15 MiB** | **5.47** | shipped, 3.9 MiB spare |

`-Oz` plus the module trims closed the gap; the three `disable_*` switches are the largest single
lever left and cost nothing — the repo contains **zero** references to any 2D physics class
(`Area2D`, `RigidBody2D`, `CollisionShape2D`, `TileMap`, …), zero 2D navigation classes and zero XR
classes. A card game is Control nodes and tweens.

Two further levers were measured and **declined**. Recorded so nobody re-measures them:

| Declined lever | raw | brotli | why not |
|---|---:|---:|---|
| `deprecated=no` | −0.45 MiB | −0.08 MiB | Deprecated calls fail at RUN time, not parse time. Buying 0.08 MiB over the wire with a possible crash in a rarely-hit path is a bad trade |
| `module_text_server_adv_enabled=no` | −1.53 MiB | −0.53 MiB | Costs OpenType shaping, GPOS kerning and every future non-Latin locale. Note this is far less than the ~8 MiB of ICU you would expect — `-Oz` and LTO already strip the unused half. Declined while there is headroom |

Both were real builds, not estimates; `tools/build_web_template.sh` carries the same table.

Every module opt-out was checked against this repo before it was taken, and the script documents
each one at the call site — including the ones deliberately **kept**, which is the more useful
half of the list. `enet` is the sharpest: `MultiplayerSession` names `ENetMultiplayerPeer`, GDScript
resolves class names at parse time, and a bare type annotation in a reachable script is enough to
take the whole boot down if the module is gone. That is the same rule `disable_3d` already imposes
(see `docs/systems/build/icons-tcg.md` → "The rule this imposes on the code") — it applies to **any**
module you remove, not just the 3D ones.

The template is a **build prerequisite**: without it the web preset fails to export.

### 2. The art — `addons/lowres_art/`

92% of the micro-build pack is art. The desktop build imports it at 768 px and `lossy_quality 0.9`,
which is the right trade for a download-once binary and the wrong one for a blocking first load.

`addons/lowres_art/` re-encodes it at export time, for exports carrying the `lowres_art` feature
only. Same mechanism as `addons/tcg_only_strip/` — `_customize_resource()` — which, verified on
4.7.1, is called for **imported textures too**, handing the plugin the `CompressedTexture2D` keyed
by its source `.png` path. Godot then rewrites that path's `.import` inside the pack to point at the
replacement, so nothing on disk changes, no second art tree exists, and the
`assets/card_art/<season>/<id>.png` convention every consumer resolves against is untouched.

| | desktop | web | |
|---|---|---|---|
| card art | 768 px, q0.90 | **448 px, q0.75** | 15.1 MiB → 3.4 MiB |
| concept art | 768 px, q0.90 | **448 px, q0.75** | 11.0 MiB → 2.6 MiB |
| UI icons, achievement badges | lossless | **lossless** | untouched — crisp edges, under 1 MiB total |

The first shipped setting was 512 px q0.80, chosen to land near 1:1 against the ~500 px card detail
preview. It was dropped a step for a scheduling reason, not an aesthetic one: at 512/q0.80 a
complete Season 26 would have taken `index.pck` past the 25 MiB ceiling partway through the season
(see "Growth" below). At 448/q0.75 the detail preview is sampled slightly below its display size;
everywhere else card art appears — the board, the hand, the deck builder, the bounty posters — 448 px
is still above 1:1.

Retuning is two numbers in `ART_RULES` plus a bump of `CUSTOMIZATION_VERSION` — Godot keys its
export cache on the plugin's configuration hash, so without the bump a rules change is served last
run's copies.

### 3. The project icon — a repo-wide fix that landed here

`config/icon` pointed at `assets/icon.svg`: a 3.6 MiB SVG that was really a 1920×1920 PNG in a
base64 wrapper. Godot force-exports the configured icon **as a raw file** into every pack, so all
five products were carrying 3.5 MiB of it — one of the largest single files in the desktop builds,
for an app icon.

It is now `assets/icon.png`, 512×512, 101 KiB. The SVG master moved to
`shared/migrate/assets/icon_master.svg`, which every preset already excludes. This saves **3.5 MiB
on every build**, desktop and Android included, and is unrelated to the web work — it was simply
found by the same audit.

## The measured ledger

Icons TCG micro build, S25-only, same commit:

Pack payload as `tools/pck_contents.py` reports it:

| | desktop pack | web pack |
|---|---:|---:|
| before this work | 39.21 MiB | — |
| − project icon (every product) | **35.79 MiB** | 35.79 MiB |
| − LAN multiplayer + the Mods screen (web only) | — | 35.71 MiB |
| − `lowres_art` re-encode at 448 px q0.75 | — | **16.09 MiB** |

That is 16.54 MiB of `index.pck` against a 25.00 MiB ceiling — **8.46 MiB spare**.

### `index.pck` by section

Every entry attributed, not sampled — `.godot/exported/` names are mapped back to what produced them:

| Section | MiB | % pack | files |
|---|---:|---:|---:|
| customised resources — the re-encoded art + model-stripped CardDefinitions | **7.87** | 48.9% | 1,181 |
| imported assets — music 2.31, SFX 0.28, achievement badges 0.10, UI icons 0.09 | **2.93** | 18.2% | 69 |
| GDScript — `ff27` | 1.22 | 7.6% | 217 |
| GDScript — `icons_tcg` | 1.19 | 7.4% | 126 |
| GDScript — `shared` | 0.56 | 3.5% | 150 |
| customised scenes | 0.46 | 2.9% | 186 |
| GDScript — `empire_icon` | 0.38 | 2.4% | 46 |
| GDScript — `autoloads` | 0.25 | 1.6% | 40 |
| godot metadata (class cache, uid cache) | 0.17 | 1.1% | 2 |
| loose `.tres` / `.res` data | 0.16 | 1.0% | 6 |
| resource remap stubs | 0.15 | 1.0% | 1,786 |
| GDScript — `cyber_girl` 0.12, `icons_td` 0.12, `icon_brawl` 0.08, `plugin_api` 0.07, `icon_arena` 0.07 | 0.46 | 2.9% | 109 |

**Music is now the second-largest single thing in the pack** — 2.31 MiB of the 2.93 MiB of imported
assets, against 7.87 MiB of all the art put together. That was not true before the art came down.

Reproduce with `tools/pck_contents.py <pack> --sources`.

### `index.wasm` by section

| Section | MiB | % wasm | what it is |
|---|---:|---:|---|
| CODE | **17.39** | 82.2% | every compiled function body — the engine itself |
| DATA | **3.55** | 16.8% | static data: ICU tables, the default theme's SVG icons, string literals |
| ELEM | 0.15 | 0.7% | the indirect-call function table (vtables) |
| FUNCTION | 0.05 | 0.2% | function type indices |
| everything else | <0.01 | <0.1% | types, imports, exports, globals |

Reproduce with `llvm-objdump -h index.wasm` (the emsdk copy —
`/tmp/festquest-godot-build/emsdk/upstream/bin`). There is **no symbol-level breakdown available**:
`production=yes` strips the name section, so the 17.39 MiB of CODE cannot be attributed to
subsystems from the binary. Differential builds are the way to size a lever, which is what the
engine table above is.

### Levers deliberately NOT taken

Real, measured, and available if a future release needs the headroom:

Ranked by what they take off the **download**, since that is the number that matters once the build
fits:

| Lever | Worth | Status |
|---|---:|---|
| ~~`lowres_art` at 448 px q0.75~~ | −2.98 MiB | **TAKEN** — shipped. `index.pck` 19.52 → 16.54 MiB |
| Re-encode the two music tracks | −0.72 MiB at 96 kbps, −1.29 at 80 | Now the second-biggest item in the pack. But the import is shared, so it changes the tracks for **every** product, not just web — and audio artefacts are more audible than image softening |
| Push `lowres_art` to 384 px q0.70 | −1.00 MiB | The next step down. 384 px is meaningfully below the ~500 px the card detail preview occupies, so this one softens visibly. There is 8.46 MiB of headroom; do not spend the quality until something needs the room |
| Exclude sibling-layer GDScript (`empire_icon`, `icons_td`, `icon_arena`, `icon_brawl`) | −0.66 MiB | **Blocked, and not by what the earlier audit assumed** — see below |
| Drop the concept-art gallery from web | −2.6 MiB | Product decision, already settled: the gallery ships everywhere (`docs/TCG_MICRO_BUILD_AUDIT.md` Finding 2) |

### Why the sibling-layer prune is blocked

Worth writing down because two plausible routes were tried and both fail, for different reasons.

**`exclude_filter` cannot do it.** Each of those four layers registers a save-manager AUTOLOAD in
`project.godot`, and Godot instantiates every autoload at boot regardless of feature tags. Excluding
`empire_icon/*` does not slim the build — it produces four
`Failed to instantiate an autoload, can't load from path` errors at boot. Measured, not predicted.

**An export plugin cannot do it either.** `EditorExportPlugin._export_file()` — the only per-file
hook, and the one `skip()` belongs to — is **never called for `.gd` files**. Godot compiles GDScript
to `.gdc` in a separate pass that bypasses export plugins entirely. Instrumented on 4.7.1: over a
full micro-build export the hook saw scenes, resources and imported assets, and not one script. So
the `skip()`-the-unreachable-set idea in `BuildProfile.MINI_3D_STRIPPED_GLOBS`' notes works for
models and scenes but **cannot** prune bytecode.

What is left is one of two small refactors, and `tools/pack_reach.py` has already done the hard part
of both: it proves the four save managers have **zero** hard dependencies on the rest of their
layers (4 files, 15.7 KiB out of 1,246 KiB).

1. **Move those four scripts** somewhere shared and repoint the four `[autoload]` lines. Then
   `empire_icon/*` and friends become a one-line `exclude_filter` entry.
2. The `LayerBootstrap` autoload from `docs/TCG_MICRO_BUILD_AUDIT.md` Finding 4, which is the same
   idea generalised.

### Would converting the source PNGs to WebP help?

No — not by a single byte of any build. Measured across all 338 images:

| | on disk |
|---|---:|
| sources as PNG (today) | 180.95 MiB |
| sources as WebP q90 | 25.26 MiB |
| **difference in any shipped pack** | **0** |

Godot never ships a source image. It re-encodes every one into a `.ctex` at import time and it is
the `.ctex` that lands in the pack — and for card and concept art that `.ctex` **already contains
lossy WebP**, which is exactly what `compress/mode = Lossy` means and what `addons/lowres_art/`
re-emits at 512 px q0.80. Converting the sources would shrink the git repository by ~156 MiB and
break the `<id>.png` convention that `CardDatabase`, `ConceptArtLibrary`, both export manifests and
mod art all resolve against.

The only textures still shipping lossless are the achievement badges and UI icons — 45 files worth
**0.19 MiB in the pack**, deliberately lossless because crisp edges matter there. There is no
meaningful WebP win left; the lever is the `ART_RULES` quality point, not the container.


## What the browser does not get

Gated through `BuildProfile`, never through a bare `OS.has_feature("web")` at the call site:

| Predicate | Effect |
|---|---|
| `is_web()` | the general question — true on the web export of any product |
| `has_lan_multiplayer()` | false → the **MULTIPLAYER** item is hidden. A tab has no UDP broadcast for the server browser and cannot accept an inbound ENet connection; the flow would advertise nothing and find nothing rather than fail loudly |
| `has_mods_menu()` | false → the **MODS** item is hidden, and with it the whole UnifiedMods screen and its Dev Tools toggle. There is no filesystem for a player to install a pack into, and no reason to expose developer tooling on a public URL |
| `can_quit()` | false → the **EXIT** item, the title screen's ✕ and the Esc-at-title confirmation all go. `SceneTree.quit()` in a browser leaves a frozen canvas, which reads as a crash, not an exit |

**The web title screen is CAMPAIGN and QUICKPLAY vs AI, and nothing else.** The remaining two are
`SIZE_EXPAND_FILL`, so they take the freed height instead of leaving a gap.

Those sections are also **left out of the pack**, which takes a code change, not just a filter: the
title controller used to name `MultiplayerSession`, `NetTournamentBridge`,
`TournamentLeaderController`, `TournamentClientController` and `UnifiedMods` directly, and GDScript
resolves class names at parse time — so naming them made the files impossible to exclude. They now go
through `MULTIPLAYER_SESSION_PATH` and friends and are loaded on first use, the same seam pattern the
`disable_3d` 3D classes use, applied to a **product** axis instead of an engine one.

| Excluded from the web pack | |
|---|---:|
| `icons_tcg/scenes/multiplayer_*`, `icons_tcg/scripts/multiplayer_*`, `icons_tcg/scripts/net/*` | |
| `tournament_leader_controller.gd`, `tournament_client_controller.gd` | |
| `shared/ui/unified_mods.gd` | |
| **total** | **80.7 KiB** |

Be honest about that number: it is **0.4% of the pack**. The reason to do it is the product — the web
build is a two-button card game, and a public URL should not carry a LAN stack or a dev-tools toggle
it can never open — not the bytes. `DevCheats` and the `DevTools` autoload do stay, because a
`class_name` reference from the (kept) Mods call site and the `[autoload]` list respectively pin
them; only the screen that reaches them is gone.

Everything else is unchanged: saves live in `user://` (IndexedDB, synced by Godot), the Campaign
board, deck builder, shop, gallery, jukebox, achievements and Icons 101 all work as they do on
desktop.

Text rendering is **not** a difference: the shipped template keeps the advanced text server, so
fonts shape and kern identically to desktop.

### The console is clean, and staying that way takes a rule

Every 3D seam now asks `BuildProfile.has_3d()` **before** it loads, not just before it uses the
result:

```gdscript
func _map_context() -> Object:
	if not BuildProfile.has_3d():
		return null
	if _map_context_script == null:
		_map_context_script = load("res://ff27/scripts/map_context.gd") as GDScript
```

Without that first check the load still *fails safely* — the caller already handled null — but Godot
logs the whole parse failure on the way, and in a `disable_3d` build that was 25 red errors in every
player's devtools. On desktop nobody looks at stdout; in a browser it reads as a broken game.

**The rule: in a build without 3D, do not ask for a 3D script at all.** `has_3d()` guards the
`load()`, not the use. Guarded seams today: `OceanState`, `ZoneData`, `SkillTreeLibrary`,
`FF27SaveManager` (map context, world builder, dropped items, new-game seed reset), `AssetPickerGrid`,
plus the ones that already had it — `VideoSettings`, `PlayerCharacter`, `DevCheats`,
`CardEditorController`, `PauseOverlay`. A fresh web boot now logs **zero** errors.

## Growth: what a card costs, and how many more fit

The 25 MiB ceiling turns "can we add a season" into a question with a number for an answer.
`tools/card_cost.py` computes it from the real packs — attributing every byte to individual cards
rather than estimating — and projects forward. Re-run it whenever the card count moves.

### Measured, Season 25 as shipped (196 cards, 201 art images)

| | desktop | web |
|---|---:|---:|
| card art, total | 15.06 MiB | 3.47 MiB |
| — per art image | 76.8 KiB | 17.7 KiB |
| card data (`.res`), total | 390.9 KiB | 401.2 KiB |
| — per card | 1.99 KiB | 2.05 KiB |
| — plus its `.tres.remap` stub | 0.11 KiB | 0.11 KiB |

**The marginal cost of one more card:**

| | desktop | web |
|---|---:|---:|
| data only — a card with no art yet | **2.10 KiB** | **2.16 KiB** |
| data + its art image | **78.9 KiB** | **19.9 KiB** |

Art is **97% of what a card costs on desktop and 89% on web**. A card's rules, stats, keywords and
flavour text are two kilobytes; the picture is seventy-seven (or eighteen). That is the same finding
the original audit made about the build as a whole, restated per card — card *design* is effectively
free and card *art* is the entire budget.

### Projection

Art cost is measured from **S26's own images**, not assumed from S25's, because a busier season
costs more per image. They come out close: 72.0 KiB desktop / 15.7 KiB web against S25's 76.8 / 17.7.

| Scenario | desktop pack | web `index.pck` | headroom |
|---|---:|---:|---:|
| today — S25 only | 35.80 MiB | 16.54 MiB | 8.46 MiB |
| + S26 as it stands (125 cards, 55 art) | 39.92 MiB | 17.65 MiB | 7.35 MiB |
| + 50 fully-arted cards | 39.41 MiB | 17.41 MiB | 7.59 MiB |
| + 100 fully-arted cards | 43.03 MiB | 18.28 MiB | 6.72 MiB |
| + 200 fully-arted cards | 50.26 MiB | 20.02 MiB | 4.98 MiB |
| **+ S26 complete (251 cards + 251 art)** | 53.95 MiB | **20.91 MiB** | **4.09 MiB** |
| …the same, art at 384 px q0.70 | 53.95 MiB | 19.91 MiB | 5.09 MiB |

**A complete Season 26 fits, with 4.09 MiB to spare.** It did not at the previous 512 px q0.80
setting — it landed at 25.82 MiB, over the ceiling by 0.82 MiB — which is why the quality point was
dropped. Season 27 has room after it.

**Room remaining:** **485 more fully-arted cards** at today's 448 px q0.75, or 631 at 384 px q0.70.
Cards without art are almost free by comparison — the pack could take **4,000** of those.

Three things this projection deliberately excludes, because they are choices rather than
consequences: S26 concept art (1 image so far; ~17 KiB each on web), S26 deck `.tres` (negligible),
and any new keyword or system, which lands in the engine and GDScript rather than in card data.

Re-run it any time with `tools/card_cost.py` — it reads the live `ART_RULES` out of
`addons/lowres_art/`, so retuning the quality point retunes the projection with it.

## Deployment: Cloudflare Pages

`tools/build_web.sh` exports the preset and assembles `build/iconstcg_web_dist/`:

```
_headers                 cross-origin isolation + cache policy   (deploy/web/_headers)
_redirects               /  →  /v/<version>/index.html           (generated from the template)
v/<version>/             index.html, .js, .wasm, .pck, worklets, PWA manifest + service worker
```

### Why the version is in the path

The wasm and pck keep the same filenames every build. Caching them hard at the *browser* would pin a
returning player to whatever build they first loaded — and Cloudflare purging its edge cache on each
Pages deploy does nothing about that. Putting the payload under `/v/<version>/` makes every build a
new URL, which is what makes `Cache-Control: immutable` correct rather than a trap. The single
uncached hop is the 302 at `/`.

`<version>` is `Constants.BUILD_VERSION` — one source of truth, the same string the title screen
shows.

### Cross-origin isolation is required

The template is built **with threads**, so the browser only hands it `SharedArrayBuffer` inside a
cross-origin-isolated document. `deploy/web/_headers` sets `Cross-Origin-Opener-Policy: same-origin`
and `Cross-Origin-Embedder-Policy: require-corp` for that reason. Remove them and the game does not
boot. Every asset is same-origin, so nothing needs a CORP header of its own.

If the build ever has to run inside a third-party iframe that cannot set those headers, rebuild with
`tools/build_web_template.sh 4.7.1-stable no` and set `variant/thread_support=false` on the preset.
The template and the preset flag must move together.

### Publishing

```bash
tools/build_web_template.sh          # once per engine version (~20 min)
tools/build_web.sh                   # export + package + limit check
tools/build_web.sh --deploy          # …and publish
```

`--deploy` shells out to `wrangler pages deploy` (or `npx wrangler`), so the account has to be
authenticated once with `npx wrangler login`. `--project-name` selects the Pages project; the
default is `icons-tcg`.

The free tier is a comfortable fit: unmetered requests and bandwidth, 500 builds/month, and this
deployment is **17 files** against the 20,000 limit — the pack is one file, not 4,000.
