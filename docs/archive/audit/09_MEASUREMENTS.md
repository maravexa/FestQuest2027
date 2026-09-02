# Appendix — Measurements & Methodology

Every empirical number in this audit was produced by a command recorded here, so any of it can be
re-run and challenged. Baseline: commit `0e2401e7`, clean working tree, Godot 4.7.1 stable
(`/sbin/godot`), Linux.

Probe scripts referenced below live in the session scratchpad, not the repo. They are reproduced
in full at the bottom of this file so they can be recreated.

---

## 1. Compile gate

```bash
godot --headless --editor --quit
```

**Result: clean.** Zero script parse/compile errors across the whole project.
One warning:

```
WARNING: res://test_cyber_girl.tscn:3 - ext_resource, invalid UID:
         uid://m0mxp1m7e5xw - using text path instead: res://test_cyber_girl.gd
```

This is the correctness floor for the rest of the audit: nothing below is a compile failure.

---

## 2. What actually ships — real export, not inference

```bash
godot --headless --export-pack "Icons TCG — Linux" <scratch>/tcg.pck
```

**Pack size: 41,914,876 bytes (41.9 MB).** 4,839 files.

Manifest captured by re-running the export and scraping the storage log:

```bash
godot --headless --export-pack "Icons TCG — Linux" <scratch>/tcg.pck 2>&1 \
  | grep -oP 'Storing File: \Kres://\S+' | sed 's/\x1b\[[0-9;]*m//g' > pack_manifest.txt
```

### Top-level composition

| path | files | note |
|---|---:|---|
| `.godot` | 1740 | 1225 `.exported` remaps + **513 imported textures (33 MB)** |
| `shared` | 1245 | |
| **`ff27`** | **579** | 358 scripts, 126 scenes, 60 types, 17 dev, 8 data, 6 materials, 4 shaders |
| `assets` | 514 | 354 card_art, 96 concept_art, 29 achievements, 23 audio, 12 icons |
| `icons_tcg` | 244 | the actual product |
| **`empire_icon`** | **92** | |
| `autoloads` | 80 | |
| `plugin_api` | 69 | |
| `cyber_girl` | 57 | |
| **`icons_td`** | **56** | |
| `data` | 40 | |
| `addons` | 38 | |
| **`icon_arena`** | **38** | |
| **`icon_brawl`** | **37** | |
| `core` | 6 | |
| root | 3 | `test_cyber_girl.gd`, `test_cyber_girl.tscn`, `project.binary` |

The TCG preset's `exclude_filter` strips **asset payloads only** (`ff27/assets`,
`shared/data/outfits`, `shared/3d/bodies`, `empire_icon/assets`, `mods`, `tools`, `docs`). It
strips no sibling-layer *code*.

> **Honest framing.** 33 of the 41.9 MB is imported textures. Every byte of dead sibling-layer
> code together is a few MB. Removing it is a **maintenance and boot-cost** win, **not** a
> download-size win. This report does not claim otherwise.

---

## 3. Memory — the headline measurement

### 3a. Boot profile

`boot_probe.gd`, run as `godot --headless --script boot_probe.gd`:

```
[boot] frame2   t=438ms
[boot] autoload children of /root: 48
[boot] cards loaded: 492
[boot] frame120 t=2657ms
[boot] texture cache entries: 492
[boot] cached textures: 258
[boot] static mem: 400.5 MB
```

Within **2.66 seconds** of boot — before a menu is drawn, before a match starts —
`CardDatabase._preload_textures_async()` (`autoloads/02_card_database.gd:36,438`) has warmed the
entire card set into an **unbounded** `_texture_cache`, taking the process to **400.5 MiB static
memory**.

### Texture format — measured, not assumed

An early draft of this appendix computed texture memory as width×height×**4** (RGBA8). That was
wrong. `fmt_probe.gd` reads `Texture2D.get_image().get_format()` and the real `get_data().size()`:

```
[fmt] textures: 258
[fmt] format enum -> count: { 4: 258 }   (Image.FORMAT_RGB8=4, RGBA8=5)
[fmt] actual decoded bytes: 305080314 (290.9 MiB)
[fmt] static mem now: 400.5 MiB
```

Card art has no alpha channel, so all 258 textures decode to **RGB8 at 3 bytes/px**:
768×512×3 = **1.13 MiB** per card, **290.9 MiB** for the set — not the 386.9 MB an RGBA8
assumption produces. Static memory (400.5 MiB) is unaffected either way.

The cause is still the import setting rather than file size: `compress/mode=1` (Lossy/WebP) is
small on disk but decodes to **uncompressed** RGB8 in memory.

This is a headless run using the dummy renderer; on real hardware, GPU-side allocation is
additional.

### Boot cost of the warmer

The warmer is **not** free background work. Measured main-thread blocking cost of the
8-textures-per-frame loop: **1.99 s**. It runs to completion whether or not the player ever
opens a screen that shows those cards.

### Peak, not baseline

Opening the concept-art gallery's S25 tab loads all 94 season images at full 768×1075 **RGBA8**
to draw 280 px thumbnails — a further **297.0 MiB**, peaking the process at **697.7 MiB**. That
does not fit TIER-2GB at all and thrashes shared VRAM on TIER-4GB.

### 3b. Working-set breakdown

`mem_probe.gd`:

```
[mem] baseline static mem (cards loaded, warmer running): 115.7 MB
[mem] textures with art, by dimension: { "768x512": 255, "756x512": 3 }
[mem] after full walk, static mem: 400.5 MB
```

Deck sizes bound the real working set (`autoloads/constants/tcg_constants.gd:120`):
STANDARD 40, XL 80, RAINBOW 40/80, TEST 10. `MAX_HAND_SIZE` 7, `TCG_OPENING_HAND_SIZE` 5,
`TCG_MAX_TURNS` 50. A match therefore needs at most ~160 distinct card textures — and fewer in
practice, given copy limits — against the **258 currently held resident**.

At the measured 1.13 MiB/card (RGB8):

| bounded cache | textures | memory |
|---|---:|---:|
| *(current)* warm all, never evict | 258 | **290.9 MiB** |
| LRU 160 — worst case, two 80-card XL decks | 160 | 180.4 MiB |
| LRU 80 — two STANDARD 40-card decks | 80 | 90.2 MiB |
| LRU 40 | 40 | 45.1 MiB |

### 3c. The two independent levers

| lever | mechanism | full-set cost | quality | `.pck` cost |
|---|---|---:|---|---|
| *(current)* warm everything, never evict | — | 290.9 MiB | — | — |
| **Bounded LRU cache** | evict least-recently-used above N | 160→180 · 80→90 · 40→45 MiB | **none** | none |
| **`compress/mode=2`** (VRAM Compressed) | stays block-compressed in VRAM | **48 MiB** (measured **6.0×** cut) | some loss on painted art | **larger** — measured; VRAM formats do not shrink on disk the way WebP does |

They **stack**: LRU-80 + VRAM compression ≈ **15 MiB** of texture memory.

Presented as a matrix rather than a single recommendation because the `.pck`-size cost of VRAM
compression trades directly against the memory win, and the right answer differs per hardware
tier. Note the 6.0× figure is a *measured* re-import result, not the 4× the format's
bits-per-pixel would predict — the source WebP is being compared against a block format that also
drops the unused alpha channel.

---

## 3d. CPU — measured, and emphatically not a problem

```bash
godot --headless --script tools/tcg_sim/sim_matches.gd -- --games=... --seed=20250 --progress
```

**4,200 simulated matches in 84.9 s = 20.2 ms/match**, at a mean of 28.12 turns — roughly
**1.4 ms per AI turn**. That is close to the ~18 ms/match the `tools/tcg_sim/README.md` claims,
so the simulator's own figure holds.

No optimization effort belongs in the match loop. The three FF27-only autoloads that tick every
frame in the standalone cost a combined **1.568 µs/frame** — a hygiene issue, not a performance
one, and the report treats it as such.

### Simulator self-test — FAILS on HEAD

```bash
godot --headless --script tools/tcg_sim/sim_matches.gd -- --selftest --games=400
```

**Fails at the default seed.** This is the project's only automated correctness gate, and it is
red on the commit being shipped. Detail in `05_MATCH_ENGINE.md`.

---

## 4. Card art coverage

Computed by resolving every card `.tres` id against `assets/card_art/` using the same season-prefix
stripping logic as `CardDatabase._default_texture_path()`.

| season | cards | with art | coverage |
|---|---:|---:|---:|
| S25 | 196 | 196 | **100 %** |
| S26 | 251 | 55 | **22 %** |
| S27 | 42 | 4 | **10 %** |

Missing by guild: motley_flotilla 39, black_banner 38, painted_sirens 33, gilded_galley 32,
scraphaulers 28, redfang_armada 13, crescent_academy 13, and all six S27 corps (3–6 each).

**Orphaned art that ships but no card resolves to it (9 files):**
`s25/il_rachels_amulet`, `s25/il_special_firebomb`, `s25/mg_special_dispel`, `s25/sl_vampire`,
`s25/tf_dawnbreaker_matt`, `s27/mt_emp_grenade`, `s27/mt_ping_grenade`, `s27/mt_railgun`,
`s27/rs_toxic_grenade`.

(Base art PNGs: 264. Matched: 255. The remaining 90 of the 354 total PNGs are legitimate theme
variants under `beach/`, `halloween/`, etc.)

---

## 5. Smoke test of the actual shipped artifact

```bash
./build/iconstcg/IconsTCG_0.4.1-Alpha.x86_64 --headless --quit-after 180
```

**It boots and exits 0.** But it emits **64 lines of stdout diagnostics and 474 stderr lines**:

| stream | count | source |
|---|---:|---|
| stdout `[DIAG]` | 11 | `CardDatabase._diagnose_card_loading()` — the self-labelled `TEMP DIAGNOSTIC — remove after root cause is found` (`autoloads/02_card_database.gd:35,52`). It prints `context: EXPORT (editor=false template=true)` — it *detects* it is in a release build and prints anyway. |
| stdout `[PERSIST-DIAG]` | 12 | 52 emit sites across `autoloads/profile_manager.gd` (18), `autoloads/03_card_collection_manager.gd` (17), `autoloads/04_currency_manager.gd` (17). **Dumps raw save-file JSON** — username, absolute profile paths, card collection, currency balances. |
| stderr `CardDatabase: card art not found for: <id>` | 235 | one per art-less card, every boot (`autoloads/02_card_database.gd:284`) |
| stderr `ItemDatabase: Unknown item_id 'pendant'` | 1 | `ff27/scripts/equipment_database.gd:149` → `res://ff27/assets/gear/Necklace Pendant.glb`, a path the TCG `exclude_filter` strips |

That last line is the load-bearing one: it is **direct proof that the 19 dead non-TCG autoloads
execute real work at boot in the standalone**, and that at least one already fails against
excluded assets. It is the strongest single argument for the autoload-trimming work.

---

## 6. Version and release plumbing

| location | value |
|---|---|
| `autoloads/constants/constants.gd:20` `BUILD_VERSION` | `"0.4.1-Alpha"` — source of truth, shown in the About screen |
| `export_presets.cfg:399` `export_path` | `build/iconstcg/IconsTCG_0.4.1-Alpha.x86_64` |
| `export_presets.cfg:449` `export_path` | `build/iconstcg/IconsTCG_0.4.1-Alpha.exe` |
| `export_presets.cfg` macOS `application/short_version` / `version` | generic `"1.0.0"` |

Three independent encodings, nothing syncing them, all still on `0.4.1`.

`project.godot:21` — `config/features=PackedStringArray("4.7", "GL Compatibility")`.
`.github/workflows/release.yml` — `GODOT_VERSION: "4.6"`, builds only the three full-game presets,
no Icons TCG job.

No `LICENSE` or `COPYING` file exists. `README.md:79-81` reads "License / TBD".

---

## 7. Probe scripts

### `boot_probe.gd`

```gdscript
extends SceneTree

var _frames: int = 0
var _t0: int = 0

func _initialize() -> void:
	_t0 = Time.get_ticks_msec()

func _process(_d: float) -> bool:
	_frames += 1
	if _frames == 2:
		var db: Node = root.get_node_or_null("/root/CardDatabase")
		print("[boot] frame2 t=%dms" % (Time.get_ticks_msec() - _t0))
		print("[boot] autoload children of /root: %d" % root.get_child_count())
		if db:
			print("[boot] cards loaded: %d" % db.get_all_cards().size())
	if _frames == 120:
		var db: Node = root.get_node_or_null("/root/CardDatabase")
		print("[boot] frame120 t=%dms" % (Time.get_ticks_msec() - _t0))
		if db:
			var cache: Dictionary = db.get("_texture_cache")
			print("[boot] texture cache entries: %d" % cache.size())
			var bytes: int = 0
			var nonnull: int = 0
			for k in cache.keys():
				var tex: Object = cache[k]
				if tex != null and tex is Texture2D:
					nonnull += 1
					bytes += tex.get_width() * tex.get_height() * 4
			print("[boot] cached textures: %d, RGBA8 bytes: %d (%.1f MB)" % [
				nonnull, bytes, bytes / 1048576.0])
		print("[boot] static mem: %.1f MB" % (OS.get_static_memory_usage() / 1048576.0))
		return true
	return false
```

Note the two headless-tool gotchas documented in `tools/tcg_sim/README.md` apply here: autoload
names are not global identifiers while a `--script` tool compiles, so the probe fetches
`CardDatabase` from the tree by path; and autoload `_ready()` runs after
`SceneTree._initialize()`, so all work happens from `_process()` on a later frame.

### `mem_probe.gd`

Same structure; walks `db.get_all_cards()` calling `get_card_texture()` on each, buckets the
results by `get_width()×get_height()`, and multiplies by 4 bytes/px for the RGBA8 figure.

---

## 8. What was *not* measured

Stated plainly so the report is not read as more complete than it is.

- **No real-GPU measurement.** Every memory number is from the headless dummy renderer. Actual
  VRAM behaviour on a GL 3.3 iGPU — driver-side texture residency, format promotion, whether
  `compress/mode=2` picks S3TC or BPTC on old Intel — is inferred from the format math, not
  observed. The tier table should be validated on real hardware before it drives a decision.
- **No frame-time profiling of the live UI.** The match engine was exercised headless; the
  rendered board with cards, hover previews and effects was not.
- **No multi-resolution visual verification.** Resolution independence was traced statically, not
  screenshotted at 1280×720 / 1366×768.
- **No LAN multiplayer testing.** The netcode ships and is documented, but nothing here exercises
  a two-peer session.
- **No verification that the fixes work.** This audit measured the current state. Nothing here
  proves a proposed remediation achieves its predicted number.

## 9. Corrections made during the audit

Recorded because the adversarial-verification pass exists precisely to catch these, and hiding
them would misrepresent the report's reliability.

- **Texture memory was overstated by 33 % in an early draft** (386.9 MB assumed RGBA8 vs the
  measured 290.9 MiB RGB8). Corrected in §3a after `fmt_probe.gd` read the actual image format.
- **The `OceanState` boot cascade was overstated.** The first draft claimed 69 resource loads
  eliminated and "16 scene instantiations". Verification established that 37 of the 69 are
  `mh_*.tres` cosmetics pulled by `CosmeticsCatalog._static_init()`, which `PlayerCharacter` also
  references — so they move rather than disappear. Real saving is **~32 loads**, and `preload()`
  loads a `PackedScene` without instantiating anything. §`01_ARCHITECTURE.md` carries the
  corrected version.
- **S27's shipped weight was overstated** as 4.1 MB (source PNG size); the imported cost in the
  pack is **0.66 MB**.
- One finding was **REFUTED** outright by verification and has been dropped from the report
  (a claim that two of three TCG theme contexts are unreachable in the standalone).

Of 97 findings, **94 were confirmed** by an independent verifier, 1 plausible, 1 unverified,
1 refuted. **76 carry a verifier correction** narrowing or qualifying the original claim; those
corrections are reflected in the per-area reports rather than the original wording.
